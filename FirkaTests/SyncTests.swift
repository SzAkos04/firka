import Foundation
import Testing
@testable import Firka

/// A whole KRÉTA account behind the stub. Endpoint names in `fail` answer 500.
struct FakeKreta {
    var grades = [gradeJSON("g1", 5, 100), gradeJSON("g2", 3, 100)]
    var lessons: [String] = []
    var absences: [String] = []
    var inbox = [inboxJSON(1), inboxJSON(2, kind: "ELKULDOTT"), inboxJSON(3, deleted: true)]
    var messageBody = "Teljes szöveg"
    var fail: Set<String> = []
    /// Timetable weeks (Mondays) that answer 500.
    var failWeeks: Set<Date> = []

    static func name(_ r: URLRequest) -> String {
        let p = r.url!.path
        if p.hasSuffix("/postaladaelemek/sajat") { return "postaladaelemek" }
        if p.contains("/postaladaelemek/") { return "uzenet" }
        if p == "/connect/token" { return "token" }
        return p.components(separatedBy: "/sajat/").last ?? p
    }

    func reply(_ r: URLRequest) -> Stub.Reply {
        let n = Self.name(r)
        if fail.contains(n) { return .init(status: 500, body: "") }
        let day = DateFormatter()
        day.locale = Locale(identifier: "en_US_POSIX")
        day.timeZone = .school
        day.dateFormat = "yyyy-MM-dd"
        if n == "OrarendElemek", failWeeks.contains(where: { r.query["datumTol"] == [day.string(from: $0.adding(days: -1))] }) {
            return .init(status: 500, body: "")
        }
        let list = { (items: [String]) in Stub.Reply(body: "[" + items.joined(separator: ",") + "]") }
        switch n {
        case "TanuloAdatlap": return .init(body: studentJSON)
        case "Ertekelesek": return list(grades)
        case "OrarendElemek": return list(lessons)
        case "Mulasztasok": return list(absences)
        case "OsztalyCsoportok":
            return list([#"{"OktatasNevelesiFeladat":{"Uid":"1,Gimnazium"},"IsAktiv":true}"#,
                         #"{"OktatasNevelesiFeladat":{"Uid":"2,Regi"},"IsAktiv":false}"#])
        case "Ertekelesek/Atlagok/OsztalyAtlagok":
            return list([#"{"Tantargy":\#(subjectJSON),"OsztalyCsoportAtlag":3.87}"#, #"{"Tantargy":\#(historyJSON),"OsztalyCsoportAtlag":0}"#])
        case "postaladaelemek": return list(inbox)
        case "uzenet": return .init(body: inboxJSON(1, text: messageBody))
        case "token": return .init(body: grantJSON(access: "acc2"))
        default: return list([])
        }
    }
}

/// A store logged in to `fake`, with `cache` on disk (the suites that call it hold a SavedAppState).
@MainActor func store(cache: Snapshot? = nil, _ fake: FakeKreta = FakeKreta()) -> AppStore {
    testToken().save()
    cache?.save(widget: false)
    Stub.start(fake.reply)
    return AppStore()
}

/// Week downloads answered in the order a test chooses: call n waits for `gates[n]`, then gives `answers[n]`.
final class ScriptedWeeks: SchoolProvider, @unchecked Sendable {
    var answers: [Result<[Lesson], Error>]
    let gates: [Gate]
    let asked: [Gate]
    private var calls = 0
    init(_ answers: [Result<[Lesson], Error>]) {
        self.answers = answers
        gates = answers.map { _ in Gate() }
        asked = answers.map { _ in Gate() }
    }
    /// What a sync brings; nil: it fails as offline.
    var snapshot: Snapshot?
    func fetch(old: Snapshot?) async throws -> Snapshot {
        guard let snapshot else { throw URLError(.notConnectedToInternet) }
        return snapshot
    }
    /// When set, a successful answer is the asked week's lessons from here (each call still held by its own gate).
    var byWeek: [Date: [Lesson]]?
    /// Every week asked, in order.
    private(set) var requested: [Date] = []
    func week(_ start: Date) async throws -> [Lesson] {
        let n = calls
        calls += 1
        requested.append(start)
        asked[n].release()
        await gates[n].wait()
        let answer = try answers[n].get()
        return byWeek.map { $0[start] ?? [] } ?? answer
    }
    func fullMessage(_ id: String) async throws -> String? { nil }
    func download(_ a: Firka.Attachment) async throws -> Data { Data() }
}

/// A school system of the tests' own: the store must work with any provider, not only KRÉTA.
final class FakeProvider: SchoolProvider, @unchecked Sendable {
    var snapshot = Snapshot()
    var weeks: [Date: [Lesson]] = [:]
    var bodies: [String: String] = [:]
    var fetches = 0
    /// What a sync, a week or a message's text fails with; a download's own answer (nil: the file's name).
    var fetchError: Error?, weekError: Error?, bodyError: Error?
    var file: Result<Data, Error>?
    /// Weeks that fail as without internet; every week asked, in order.
    var failWeeks: Set<Date> = []
    var weekCalls: [Date] = []
    /// Holds only the week downloads (a sync goes through).
    var weekGate: Gate?
    /// With a gate, every answer waits for it; `reached` opens when the first call is waiting.
    var gate: Gate?
    let reached = Gate()

    private func hold() async { reached.release(); await gate?.wait() }
    func fetch(old: Snapshot?) async throws -> Snapshot {
        fetches += 1
        await hold()
        if let fetchError { throw fetchError }
        return snapshot
    }
    func week(_ start: Date) async throws -> [Lesson] {
        weekCalls.append(start)
        await hold()
        await weekGate?.wait()
        if let weekError { throw weekError }
        if failWeeks.contains(start) { throw URLError(.notConnectedToInternet) }
        return weeks[start] ?? []
    }
    func fullMessage(_ id: String) async throws -> String? { await hold(); if let bodyError { throw bodyError }; return bodies[id] }
    func download(_ a: Firka.Attachment) async throws -> Data { await hold(); return try file?.get() ?? Data(a.name.utf8) }
}

extension Global {
    /// Syncing, logging in and out, and the app state around it, against the fake KRÉTA.
    @MainActor @Suite("Sync and app state", .serialized)
    final class Sync {
        private let saved = SavedAppState()

        @Test("read and star state survives a refresh, including removing the last star")
        func messageReadAndStarsPersist() async throws {
            var fake = FakeKreta()
            fake.inbox = [inboxJSON(1, read: false)]
            let store = store(cache: nil, fake)
            await store.refresh()
            let id = try #require(store.data.messageList.first { $0.source == "p" }?.id)
            #expect(store.data.messages.first { $0.id == id }?.unread == true)
            store.markMessageRead(id)
            store.toggleMessageStar(id)
            let saved = try #require(Snapshot.load())
            #expect(saved.starredMessageIDs == [id])
            #expect(saved.messages.first { $0.id == id }?.unread == false)
            await store.refresh()
            #expect(store.data.starredMessageIDs == [id])
            #expect(store.data.messages.first { $0.id == id }?.unread == false)
            store.toggleMessageStar(id)
            await store.refresh()
            #expect(Snapshot.load()?.starredMessageIDs?.isEmpty == true)
        }

        @Test("unread badge count across reads and refreshes")
        func unreadCount() async throws {
            var fake = FakeKreta()
            fake.inbox = [inboxJSON(1, read: false), inboxJSON(2, read: false), inboxJSON(3)]
            let s = store(cache: nil, fake)
            await s.refresh()
            #expect(s.data.unreadCount == 2)
            s.markMessageRead("p1")
            #expect(s.data.unreadCount == 1, "opened")
            fake.inbox.append(inboxJSON(4, read: false))
            Stub.start(fake.reply)
            await s.refresh()
            #expect(s.data.unreadCount == 2, "a new one; the opened one stays read")
            var other = FakeKreta()
            other.inbox = [inboxJSON(9, read: false)]
            Stub.start(other.reply)
            await s.signedIn(testToken(access: "accB", user: "masik"))
            #expect(s.data.unreadCount == 1, "only the new account's")
        }

        @Test("a full sync: everything downloaded, saved for the next launch and the widget")
        func refresh() async throws {
            let monday = Date().startOfWeek
            var fake = FakeKreta()
            fake.lessons = [lessonJSON("l1", start: monday.addingTimeInterval(8 * 3600)),
                            lessonJSON("l2", start: monday.adding(days: 7).addingTimeInterval(8 * 3600))]
            let s = store(cache: nil, fake)
            #expect(s.loggedIn && s.data.updated == nil)
            await s.refresh()
            #expect(s.error == nil)
            #expect(s.data.studentName == "Nagy László" && s.data.schoolName == "Teszt Gimnázium")
            #expect(s.data.grades.map(\.id) == ["g1", "g2"])
            #expect(s.data.lessons.map(\.id) == ["l1", "l2"], "this week and next week, once each")
            #expect(s.data.messageList.filter { $0.source == "p" }.map(\.id) == ["p1"], "received and not deleted only")
            #expect(s.data.classAverages == ["1,MAT": 3.87], "active groups only, no zero averages")
            #expect(Snapshot.load()?.grades.count == 2)
            #expect(FileManager.default.fileExists(atPath: Shared.widgetFile.path))
            let avgQueries = Stub.requests.filter { FakeKreta.name($0) == "Ertekelesek/Atlagok/OsztalyAtlagok" }
            #expect(avgQueries.map { $0.query["oktatasiNevelesiFeladatUid"] } == [["1", "1"]], "only the active group, sent twice")
            #expect(Stub.requests.first { FakeKreta.name($0) == "HaziFeladatok" }?.query["datumTol"]?.first?.hasSuffix("-09-01") == true,
                    "homework from the start of the school year")
        }

        @Test("Jegyek's numbers are kept, and worked out again when a grade, a class average or what is revealed changes")
        func gradesPage() {
            let s = store(cache: cachedSnapshot("Friss", age: 60))
            func grade(_ id: String, _ n: Int) -> Grade {
                Grade(id: id, date: budapest(2026, 12, 1), recorded: budapest(2026, 12, 1), subject: Subject(id: "m", raw: "matematika"), kind: .midYear, value: .grade, number: n, weight: 100)
            }
            s.data.grades = [grade("a", 5)]
            s.seenGrades = ["a"]
            #expect(s.gradesPage.average == 5 && s.visibleGrades.count == 1)
            s.data.grades.append(grade("b", 2))
            #expect(s.gradesPage.average == 5 && s.hiddenGrades.map(\.id) == ["b"], "not given away")
            s.reveal(grade("b", 2))
            #expect(s.gradesPage.average == 3.5 && s.gradesPage.running.last?.value == 3.5 && s.gradesPage.subjects.map(\.grades.count) == [2])
            s.data.classAverages = ["m": 4]
            #expect(s.gradesPage.classes?.theirs == 4)
            s.data.grades[1].number = 4
            #expect(s.gradesPage.average == 4.5, "corrected")
            s.data.grades.append(grade("c", 1))
            s.surpriseGrades = false
            #expect(s.visibleGrades.count == 3, "no surprises: all of them")
            #expect(s.madeGradesPage == nil, "Home's list alone doesn't work out Jegyek's chart")
            s.surpriseGrades = true
        }

        @Test("the first sync doesn't make every existing grade a surprise; later ones are")
        func surpriseSeeding() async throws {
            let s = store()
            await s.refresh()
            #expect(s.hiddenGrades.isEmpty)
            var fake = FakeKreta()
            fake.grades.append(gradeJSON("g3", 4, 100, date: "2026-11-20T08:00:00Z"))
            Stub.start(fake.reply)
            await s.refresh()
            #expect(s.hiddenGrades.map(\.id) == ["g3"])
            #expect(!s.visibleGrades.contains { $0.id == "g3" }, "hidden also from the averages")
            let g3 = try s.hiddenGrades.at(0)
            s.reveal(g3)
            #expect(s.hiddenGrades.isEmpty && s.visibleGrades.contains { $0.id == "g3" })
            #expect(s.newGradeRows.map(\.id) == ["g3"] && s.revealNotes["g3"] != nil, "stays in the list with its note")
            s.surpriseGrades = false
            s.surpriseGrades = true
            #expect(s.hiddenGrades.isEmpty, "switching it on only hides grades that come later")
        }

        @Test("surprise grades switched on over KRÉTA's empty answer: the year's grades aren't all new when they are back")
        func surpriseOverAnEmptyAnswer() async {
            let s = store()
            await s.refresh()
            s.surpriseGrades = false
            defer { s.surpriseGrades = true }
            var fake = FakeKreta()
            fake.grades = []
            Stub.start(fake.reply)
            await s.refresh()
            #expect(s.data.grades.isEmpty)
            s.surpriseGrades = true
            Stub.start(FakeKreta().reply)
            await s.refresh()
            #expect(!s.data.grades.isEmpty && s.hiddenGrades.isEmpty)
        }

        @Test("one failing extra endpoint keeps its cached data; the sync still succeeds")
        func softFailure() async throws {
            var old = cachedSnapshot()
            old.absences = try absences(#"[{"Uid":"77","Tantargy":\#(subjectJSON),"Datum":"2025-11-09T23:00:00Z","IgazolasAllapota":"Igazolt"}]"#)
            old.classAverages = ["1,MAT": 4.1]
            var fake = FakeKreta()
            fake.fail = ["Mulasztasok", "OsztalyCsoportok"]
            let s = store(cache: old, fake)
            await s.refresh()
            #expect(s.error == nil)
            #expect(s.data.absences.map(\.id) == ["77"] && s.data.classAverages == ["1,MAT": 4.1])
            #expect(s.data.grades.count == 2)
            #expect(s.data.failed == ["absences", "classAverages"], "the absences and class averages shown are the cached ones")
        }

        @Test("a list that failed on the first sync is marked failed, not empty; a later good sync clears it")
        func softFailureFirstSync() async throws {
            var fake = FakeKreta()
            fake.fail = ["HaziFeladatok", "BejelentettSzamonkeresek"]
            let s = store(cache: nil, fake)
            await s.refresh()
            #expect(s.data.homework.isEmpty && s.data.failed == ["homework", "tests"])
            Stub.start(FakeKreta().reply)
            await s.refresh()
            #expect(s.data.failed == [])
        }

        @Test("one unreadable homework or test row stops that list: the cached one stays, marked", arguments: ["homework", "tests"])
        func unreadableRow(list: String) async throws {
            var old = cachedSnapshot()
            let subject = Subject(id: "s", raw: "fizika")
            old.homework = [Homework(id: "régi", subject: subject, given: Date(), due: Date())]
            old.tests = [AnnouncedTest(id: "régi", date: Date(), announced: Date(), subject: subject)]
            let path = list == "homework" ? "HaziFeladatok" : "BejelentettSzamonkeresek"
            let dates = list == "homework" ? ["FeladasDatuma", "HataridoDatuma"] : ["BejelentesDatuma", "Datum"]
            let good = #"{"Uid":"jó","Tantargy":\#(subjectJSON),"\#(dates[0])":"2026-11-09T07:00:00Z","\#(dates[1])":"2026-11-10T07:00:00Z"}"#
            let s = store(cache: old)
            let fake = FakeKreta()
            Stub.start { r in FakeKreta.name(r) == path ? .init(body: "[\(good),{\"Uid\":\"rossz\"}]") : fake.reply(r) }
            await s.refresh()
            #expect(s.error == nil && s.data.failed == [list], "\(s.data.failed)")
            #expect((list == "homework" ? s.data.homework.map(\.id) : s.data.tests.map(\.id)) == ["régi"])
        }

        @Test("background refresh downloads, saves and records the run")
        func backgroundRun() async throws {
            var old = cachedSnapshot()
            old.messageBodies = ["9": "megnyitva közben"]
            _ = store(cache: old)
            #expect(await Background.run())
            let saved = try #require(Snapshot.load())
            #expect(saved.grades.count == 2 && saved.updated! > old.updated!)
            #expect(saved.messageBodies?["9"] == "megnyitva közben")
            #expect(UserDefaults.standard.object(forKey: Pref.lastBackgroundRun) != nil)

            Token.delete()
            #expect(await Background.run() == false, "logged out: nothing to do")
        }

        // MARK: Account switch: nothing of the previous account's survives or comes back

        private func neptun(_ who: String) -> NeptunSession {
            neptunSession(who, cookies: ["rt": who])
        }
        private nonisolated static func student(grade: Int) -> FakeNeptun {
            var f = FakeNeptun()
            f.results = ["s1": #"{"resultValue":\#(grade),"resultName":"x","passed":true}"#]
            return f
        }
        private let earlier = Semester(id: "t1", name: "2025/26/2", current: false)

        @Test("Neptun: a first sync without the course list has loaded no grades; their first download is a baseline, not news")
        func neptunFirstSyncWithoutCourseList() async throws {
            var fake = FakeNeptun()
            fake.fail = ["TakenSubjects"]
            Stub.start(fake.reply)
            let s = AppStore()
            await s.signedIn(neptun: neptun("a"))
            #expect(s.data.updated != nil && s.data.grades.isEmpty && !s.data.loadedHistory.contains("grades"))
            let before = s.data
            fake.fail = []
            Stub.start(fake.reply)
            await s.refresh()
            #expect(s.data.grades.count == 2 && s.hiddenGrades.isEmpty, "a term's results aren't surprises")
            #expect(!news(before, s.data).contains { $0.id == "grades" })
            // the list fails later: the earlier one stays the baseline, so a result after it is still news
            fake.fail = ["TakenSubjects"]
            Stub.start(fake.reply)
            await s.refresh()
            #expect(s.data.failed.contains("grades") && s.data.loadedHistory.contains("grades") && s.data.grades.count == 2)
            let stale = s.data
            fake.fail = []
            fake.results["s3"] = #"{"resultValue":5,"resultName":"Jeles","passed":true}"#
            Stub.start(fake.reply)
            await s.refresh()
            #expect(s.hiddenGrades.map(\.subject.id) == ["s3"] && news(stale, s.data).contains { $0.id == "grades" })
        }

        @Test("a second student starts clean")
        func sameUniversityDirectLogin() async {
            Stub.start(Self.student(grade: 5).reply)
            let s = AppStore()
            await s.signedIn(neptun: neptun("a"))
            #expect(s.data.grades.compactMap(\.number) == [5])
            #expect((await s.courses(semester: earlier) ?? []).compactMap(\.number) == [5])
            Stub.start { _ in .init(status: 500, body: "") }  // B's first sync fails: what's left is what was kept
            await s.signedIn(neptun: neptun("b"))
            #expect(s.data.grades.isEmpty && s.data.courses.isEmpty, "no Neptun user id to prove it's A again: a new login starts clean")
            Stub.start(Self.student(grade: 2).reply)
            #expect((await s.courses(semester: earlier) ?? []).compactMap(\.number) == [2])
        }

        @Test("two students of one university, B after A's logout: A's earlier term isn't B's")
        func sameUniversityAfterLogout() async {
            Stub.start(Self.student(grade: 5).reply)
            let s = AppStore()
            await s.signedIn(neptun: neptun("a"))
            #expect((await s.courses(semester: earlier) ?? []).compactMap(\.number) == [5])
            s.logout()
            Stub.start(Self.student(grade: 2).reply)
            await s.signedIn(neptun: neptun("b"))
            #expect(s.data.grades.compactMap(\.number) == [2])
            #expect((await s.courses(semester: earlier) ?? []).compactMap(\.number) == [2])
        }

        /// The background task's requests (KRÉTA token acc1) held until `gate` opens; the rest answered by `others`.
        private func holdBackground(_ gate: Gate, _ background: FakeKreta = FakeKreta(), others: FakeKreta = FakeKreta(),
                                    held: @escaping (URLRequest) -> Bool) {
            Stub.start { r in
                guard held(r) else { return others.reply(r) }
                var reply = background.reply(r)
                reply.until = { gate.isOpen }
                return reply
            }
        }

        @Test("a background refresh after logout writes nothing")
        func backgroundAfterLogout() async throws {
            let old = cachedSnapshot()
            let s = store(cache: old)
            let gate = Gate()
            holdBackground(gate) { _ in true }
            let run = Task.detached { await Background.run() }
            try await Stub.waitForRequest()
            s.logout()
            gate.release()
            #expect(await run.value == false)
            #expect(Snapshot.load() == nil)
            #expect(!FileManager.default.fileExists(atPath: Shared.widgetFile.path))
        }

        @Test("A's background refresh ending after B's login doesn't overwrite B's data")
        func backgroundAfterOtherLogin() async throws {
            let old = cachedSnapshot()
            let s = store(cache: old)
            let gate = Gate()
            var b = FakeKreta()
            b.grades = [gradeJSON("b1", 2, 100)]
            holdBackground(gate, others: b) { $0.value(forHTTPHeaderField: "authorization") == "Bearer acc1" }
            let run = Task.detached { await Background.run() }
            try await Stub.waitForRequest()
            await s.signedIn(testToken(access: "accB", user: "masik"))
            #expect(Snapshot.load()?.grades.map(\.id) == ["b1"])
            gate.release()
            #expect(await run.value == false)
            #expect(Snapshot.load()?.grades.map(\.id) == ["b1"], "still B's")
        }

        @Test("an older background refresh doesn't overwrite a newer sync")
        func backgroundOlderThanSaved() async throws {
            let old = cachedSnapshot()
            let s = store(cache: old)
            let gate = Gate(), foreground = Gate()
            var newer = FakeKreta()
            newer.grades.append(gradeJSON("g3", 4, 100))
            holdBackground(gate, others: newer) { _ in !foreground.isOpen }
            let run = Task.detached { await Background.run() }
            try await Stub.waitForRequest()
            foreground.release()  // from here on, requests are the app's own sync
            await s.refresh()
            #expect(Snapshot.load()?.grades.map(\.id) == ["g1", "g2", "g3"])
            gate.release()
            _ = await run.value
            #expect(Snapshot.load()?.grades.map(\.id) == ["g1", "g2", "g3"], "the older download doesn't win")
        }

        @Test("a failed background refresh keeps the newer Live Activity")
        func failedBackgroundKeepsNewerActivity() async throws {
            let old = cachedSnapshot()
            let s = store(cache: old)
            let gate = Gate(), foreground = Gate()
            var newer = FakeKreta()
            newer.lessons = [lessonJSON("new", start: Date().startOfDay.addingTimeInterval(10 * 3600))]
            Stub.start { r in
                foreground.isOpen ? newer.reply(r) : .init(status: 500, body: "", until: { gate.isOpen })  // the background one fails late
            }
            let run = Task.detached { await Background.run() }
            try await Stub.waitForRequest()
            foreground.release()
            await s.refresh()
            #expect(LessonLive.asked.last?.map(\.start) == [Date().startOfDay.addingTimeInterval(10 * 3600)])
            gate.release()
            #expect(await run.value == false)
            #expect(LessonLive.asked.last?.map(\.start) == [Date().startOfDay.addingTimeInterval(10 * 3600)],
                    "the failed refresh's older lessons don't come back")
        }

        enum Meanwhile: CaseIterable, Sendable { case logout, otherAccount, sameAccountAgain, newerRefresh }

        /// A background refresh with news (two new grades), its check of the owner's server (/api/status) held until `gate`
        /// opens and then answered 503 (down: the phone announces). KRÉTA answers `later` once `front` opens.
        private func backgroundWithHeldHealth(_ gate: Gate, front: Gate = Gate(), later: FakeKreta = FakeKreta())
            -> (AppStore, Task<Bool, Never>) {
            let old = cachedSnapshot()
            let s = store(cache: old)
            Stub.start { r in
                if r.url?.path == "/api/status" { return .init(status: 503, body: "no good poll yet", until: { gate.isOpen }) }
                return (front.isOpen ? later : FakeKreta()).reply(r)
            }
            Notifier.sent = []
            LessonLive.asked = []
            let base = URL(string: "https://push.test:8446")!
            return (s, Task.detached { await Background.run(serverSends: { await ServerPush.servesNow(base: base, active: true) }) })
        }

        @Test("a stale background refresh notifies nothing",
              arguments: Meanwhile.allCases)
        func staleBackgroundAfterHealthCheck(_ meanwhile: Meanwhile) async throws {
            let gate = Gate(), front = Gate()
            var current = FakeKreta()
            current.lessons = [lessonJSON("now", start: Date().startOfDay.addingTimeInterval(10 * 3600))]
            let (s, run) = backgroundWithHeldHealth(gate, front: front, later: current)
            try await Stub.waitForRequest { $0.url?.path == "/api/status" }
            front.release()
            switch meanwhile {
            case .logout: s.logout()
            case .otherAccount: await s.signedIn(testToken(access: "accB", user: "masik"))
            case .sameAccountAgain: await s.signedIn(testToken(access: "acc2"))
            case .newerRefresh: await s.refresh()
            }
            let asked = LessonLive.asked.count
            gate.release()
            _ = await run.value
            #expect(Notifier.sent.isEmpty, "the old login's or the older sync's news isn't announced")
            #expect(LessonLive.asked.count == asked, "its lessons don't reach the Live Activity")
        }

        @Test("overlapping background refreshes notify once")
        func overlappingBackground() async throws {
            let gate = Gate()
            let (_, first) = backgroundWithHeldHealth(gate)
            try await Stub.waitForRequest { $0.url?.path == "/api/status" }
            #expect(await Background.run(serverSends: { false }), "a second one, while the first waits for the server's health")
            gate.release()
            _ = await first.value
            #expect(Notifier.sent.map(\.id) == ["grades"])
            #expect(Snapshot.load()?.grades.count == 2)
        }

        enum Expiry: CaseIterable, Sendable { case download, healthCheck }

        @Test("an expired background refresh has no effect",
              arguments: Expiry.allCases)
        func expiredBackground(_ during: Expiry) async throws {
            let gate = Gate()
            let (_, run) = backgroundWithHeldHealth(gate)
            if during == .download {
                let open = Gate()
                Stub.start { r in
                    if r.url?.path == "/api/status" { return .init(status: 503, body: "") }
                    var reply = FakeKreta().reply(r)
                    if !open.isOpen { reply.until = { gate.isOpen } }
                    return reply
                }
                try await Stub.waitForRequest()
                run.cancel()
                open.release()
            } else {
                try await Stub.waitForRequest { $0.url?.path == "/api/status" }
                run.cancel()
            }
            gate.release()
            #expect(await run.value == false)
            #expect(Notifier.sent.isEmpty && LessonLive.asked.isEmpty)
            #expect(Snapshot.load()?.grades.isEmpty == true, "the cache as it was")

            #expect(await Background.run(serverSends: { false }))
            #expect(Notifier.sent.map(\.id) == ["grades"])
            #expect(await Background.run(serverSends: { false }))
            #expect(Notifier.sent.map(\.id) == ["grades"], "once")
        }

        @Test("background refresh notifies while the server is unhealthy")
        func backgroundAnnouncesWhileServerDown() async throws {
            let gate = Gate()
            gate.release()
            let (_, run) = backgroundWithHeldHealth(gate)
            #expect(await run.value)
            #expect(Notifier.sent.map(\.id) == ["grades"])
            #expect(LessonLive.asked.count == 1)
        }

        @Test("news downloaded while the app is left is announced; in front it's only on screen")
        func refreshEndingInTheBackgroundAnnounces() async {
            let was = Background.away
            defer { Background.away = was }
            UserDefaults.standard.set(false, forKey: Pref.serverPush)
            for away in [false, true] {
                Background.away = { away }
                Notifier.sent = []
                let s = store(cache: cachedSnapshot())
                await s.refresh()
                #expect(s.data.grades.count == 2)
                #expect(Notifier.sent.map(\.id) == (away ? ["grades"] : []))
            }
        }

        @Test("no Live Activity is ended to be started again from the background")
        func noActivityStartFromTheBackground() async {
            let was = Background.away
            defer { Background.away = was }
            for away in [true, false] {
                Background.away = { away }
                LessonLive.lastCanStart = nil
                await LessonLive.sync([], canStart: true)
                #expect(LessonLive.lastCanStart == !away)
            }
        }

        @Test("a lesson hidden or renamed may replace a Live Activity that was handed over")
        func lessonChangeMayRestartTheActivity() async {
            let s = store(cache: cachedSnapshot())
            LessonLive.lastCanStart = nil
            s.lessonsChanged()
            for _ in 0..<200 where LessonLive.lastCanStart == nil { try? await Task.sleep(for: .milliseconds(10)) }
            #expect(LessonLive.lastCanStart == true)
        }

        @Test("an older foreground download finishing last adopts the newer background data")
        func foregroundOlderThanBackground() async throws {
            let s = store(cache: Snapshot())
            let foreground = FakeProvider(), gate = Gate()
            foreground.gate = gate
            foreground.snapshot.studentName = "Old"
            s.provider = foreground
            let run = Task { await s.refresh() }
            await foreground.reached.wait()
            #expect(await Background.run())
            gate.release()
            await run.value
            #expect(s.data.grades.count == 2 && Snapshot.load()?.grades.count == 2)
        }

        /// A store on account A whose answers wait for `gate`.
        private func heldStore(_ gate: Gate) -> (AppStore, FakeProvider) {
            let a = FakeProvider()
            a.gate = gate
            a.snapshot.studentName = "A"
            a.snapshot.messageList = [Message(id: "m1", title: "A üzenete", date: .now, html: "eleje")]
            a.bodies["m1"] = "A titka"
            Token.delete()
            Stub.start { _ in .init(status: 500, body: "") }
            let s = AppStore()
            s.provider = a
            s.data = a.snapshot
            return (s, a)
        }

        @Test("a message text arriving after logout isn't kept or saved")
        func lateMessageAfterLogout() async throws {
            let gate = Gate()
            let (s, a) = heldStore(gate)
            let open = Task { try? await s.fullMessage("m1") }
            await a.reached.wait()
            s.logout()
            gate.release()
            #expect(await open.value == nil)
            #expect(s.data.messageBodies == nil && Snapshot.load() == nil)
        }

        @Test("a late week isn't cached for the next account")
        func lateWeekAfterSwitch() async throws {
            let gate = Gate()
            let (s, a) = heldStore(gate)
            let far = Date().startOfWeek.adding(days: 21)
            a.weeks[far] = [lesson("a-far", day: far, from: 600)]
            let first = Task { await s.lessons(week: far) }
            await a.reached.wait()
            s.logout()
            let b = FakeProvider()
            b.weeks[far] = [lesson("b-far", day: far, from: 600)]
            s.provider = b
            s.loggedIn = true
            gate.release()
            _ = await first.value
            #expect(await s.lessons(week: far).map(\.id) == ["b-far"])

            let gate2 = Gate()
            let (s2, a2) = heldStore(gate2)
            a2.weekError = KretaError.reauth
            let late = Task { await s2.lessons(week: far) }
            await a2.reached.wait()
            s2.logout()
            s2.provider = FakeProvider()
            gate2.release()
            _ = await late.value
            #expect(!s2.needsReauth && s2.error == nil, "A's expired login isn't the new account's")
        }

        @Test("a late week doesn't replace the sync's")
        func lateWeekAfterRefresh() async throws {
            let s = store(cache: Snapshot())
            let p = FakeProvider(), held = Gate()
            p.weekGate = held
            let monday = Date().startOfWeek, next = monday.adding(days: 7)
            p.weeks[next] = [lesson("old", day: next, from: 480)]
            s.provider = p
            s.data.syncedWeeks = [monday]  // next week failed in the last sync: downloaded when shown
            let asked = Task { await s.lessons(week: next) }
            await p.reached.wait()
            p.snapshot.studentName = "Új"
            p.snapshot.lessons = [lesson("new", day: next, from: 480)]
            p.snapshot.syncedWeeks = [monday, next]
            p.snapshot.updated = Date()
            await s.refresh()
            held.release()
            #expect(await asked.value.map(\.id) == ["new"], "the waiting caller")
            #expect(await s.lessons(week: next).map(\.id) == ["new"], "the next read")
        }

        /// Beállítások › Naptár through the real store. Week 0 comes with the last sync, week 1 downloads first, then a
        /// sync (the app back in the foreground) brings it changed while week 2 is still downloading; week 2 fails,
        /// week 3 loads empty. Each week goes in as the store has it when the calendar is written.
        @Test("the calendar gets each week's lessons and coverage as the store has them at the write")
        func calendarExportMatchesTheStore() async throws {
            let w = (0..<4).map { Date().startOfWeek.adding(days: 7 * $0) }
            var cache = Snapshot()
            cache.lessons = [lesson("c0", day: w[0], from: 480)]
            cache.syncedWeeks = [w[0]]
            cache.updated = Date()
            let s = store(cache: cache)
            UserDefaults.standard.set("A", forKey: Pref.account)
            let p = ScriptedWeeks([.success([lesson("a-old", day: w[1], from: 480)]), .failure(KretaError.http(500)), .success([])])
            s.provider = p
            let cal = FakeCalendars(), export = CalendarExport(backend: cal, defaults: UserDefaults(suiteName: "calendar-\(UUID())")!)
            let keep2 = lesson("keep2", day: w[2], from: 480), old3 = lesson("old3", day: w[3], from: 480)
            _ = export.refresh([.init(start: w[2], lessons: [keep2], loaded: true), .init(start: w[3], lessons: [old3], loaded: true)])

            let run = Task { await export.refresh(store: s, starts: w, hidden: { _ in false }) }
            await p.asked[0].wait()
            p.gates[0].release()  // week 1: "a-old"
            await p.asked[1].wait()  // week 2 waits
            var synced = Snapshot()
            synced.lessons = [lesson("c0", day: w[0], from: 480), lesson("a-new", day: w[1], from: 600)]
            synced.syncedWeeks = [w[0], w[1]]
            synced.updated = Date()
            p.snapshot = synced
            await s.refresh()
            p.gates[1].release()  // week 2 fails
            await p.asked[2].wait()
            p.gates[2].release()  // week 3: verified empty
            let out = try #require(await run.value)

            let written = Set(cal.events.values.flatMap { $0 }.compactMap(\.key))
            let want = [lesson("c0", day: w[0], from: 480), lesson("a-new", day: w[1], from: 600), keep2]
            #expect(written == Set(want.map(CalendarPlan.key)), "week 1 as the sync brought it, week 2 kept, week 3 emptied")
            #expect(out.skipped == [w[2]] && out.removed == 1, "\(out)")
        }

        /// A → B → A: the first A answers last.
        @Test("an older week download answering last changes nothing",
              arguments: ["lessons", "timeout", "reauth"])
        func weekAnswersOutOfOrder(_ late: String) async throws {
            let s = store(cache: Snapshot())
            let a = Date().startOfWeek.adding(days: 21), b = a.adding(days: 7)
            let lateAnswer: Result<[Lesson], Error> = switch late {
            case "lessons": .success([lesson("a-old", day: a, from: 480)])
            case "timeout": .failure(URLError(.timedOut))
            default: .failure(KretaError.reauth)  // the session it went out with expired; the newer one's is good
            }
            let p = ScriptedWeeks([lateAnswer,
                                   .success([lesson("b", day: b, from: 480)]),
                                   .success([lesson("a-new", day: a, from: 480)])])
            s.provider = p
            let first = Task { await s.lessons(week: a) }
            await p.asked[0].wait()
            p.gates[1].release()
            #expect(await s.lessons(week: b).map(\.id) == ["b"])
            p.gates[2].release()
            #expect(await s.lessons(week: a).map(\.id) == ["a-new"])
            p.gates[0].release()
            _ = await first.value
            #expect(await s.lessons(week: a).map(\.id) == ["a-new"], "the next read")
            #expect(s.error == nil && s.isLoaded(week: a))
            #expect(!s.needsReauth)
        }

        @Test("the timetable and the calendar's refresh want one week at once: one download, and both have its lessons", arguments: [true, false])
        func weekSharedWithTheExport(_ timetableFirst: Bool) async throws {
            let s = store(cache: Snapshot()), loader = TimetableLoad()
            let a = Date().startOfWeek.adding(days: 21)
            let p = ScriptedWeeks([.success([lesson("a", day: a, from: 480)]), .success([lesson("a", day: a, from: 480)])])
            s.provider = p
            let show = { Task { _ = await loader.load({ await s.lessons(week: a) }, stillShown: { true }) } }
            let export = { Task { _ = await s.lessons(week: a, speculative: true) } }
            let first = timetableFirst ? show() : export()
            await p.asked[0].wait()
            let second = timetableFirst ? export() : show()
            await until(0.5) { p.requested.count > 1 }
            p.gates[0].release()
            _ = await first.value
            p.gates[1].release()
            _ = await second.value
            #expect(p.requested.count == 1 && loader.lessons.map(\.id) == ["a"], "never an empty week")
        }

        /// A → A: the first fails with an expired login while the second is still out.
        @Test("an older expired week download doesn't decide",
              arguments: [true, false])
        func olderReauthWhileNewerInFlight(_ newerGood: Bool) async throws {
            let s = store(cache: Snapshot())
            let a = Date().startOfWeek.adding(days: 21)
            let p = ScriptedWeeks([.failure(KretaError.reauth),
                                   newerGood ? .success([lesson("a-new", day: a, from: 480)]) : .failure(KretaError.reauth)])
            s.provider = p
            let first = Task { await s.lessons(week: a) }
            await p.asked[0].wait()
            let second = Task { await s.lessons(week: a) }
            await p.asked[1].wait()
            p.gates[0].release()
            _ = await first.value
            #expect(!s.needsReauth, "not yet: the newer download may still answer")
            p.gates[1].release()
            let shown = await second.value
            if newerGood {
                #expect(shown.map(\.id) == ["a-new"] && s.isLoaded(week: a))
                #expect(!s.needsReauth && s.error == nil, "its session was good")
            } else {
                #expect(s.needsReauth, "both expired: the login prompt")
            }
        }

        /// A → A: the first answers while the second is still out, then the second answers.
        @Test("a superseded week download shows nothing",
              arguments: ["lessons", "error", "reauth"], [true, false])
        func supersededWeekWhileNewerInFlight(_ older: String, _ newerGood: Bool) async throws {
            let s = store(cache: Snapshot())
            let a = Date().startOfWeek.adding(days: 21)
            let olderAnswer: Result<[Lesson], Error> = switch older {
            case "lessons": .success([lesson("a-old", day: a, from: 480)])
            case "error": .failure(KretaError.http(500))
            default: .failure(KretaError.reauth)
            }
            let p = ScriptedWeeks([olderAnswer, newerGood ? .success([lesson("a-new", day: a, from: 480)]) : .failure(KretaError.http(500))])
            s.provider = p
            let first = Task { await s.lessons(week: a) }
            await p.asked[0].wait()
            let second = Task { await s.lessons(week: a) }
            await p.asked[1].wait()
            p.gates[0].release()
            #expect(await first.value.isEmpty, "the older one's caller gets what was known (nothing), not its own answer")
            #expect(!s.isLoaded(week: a) && s.error == nil && !s.needsReauth, "still loading: the newer one decides")
            p.gates[1].release()
            let shown = await second.value
            if newerGood {
                #expect(shown.map(\.id) == ["a-new"] && s.isLoaded(week: a) && s.error == nil)
            } else {
                #expect(shown.isEmpty && !s.isLoaded(week: a))
                #expect(s.error != nil, "the newer one's own failure is said")
            }
            if newerGood { #expect(await s.lessons(week: a).map(\.id) == ["a-new"], "the next read: from memory") }
        }

        /// A screen's two loads of one week (a reload after a sync, and a retry): which answers first is the argument.
        @Test("of two week loads only the newer lands",
              arguments: [false, true])
        func overlappingScreenLoads(_ newerFirst: Bool) async throws {
            let s = store(cache: Snapshot())
            let a = Date().startOfWeek.adding(days: 21)
            let p = ScriptedWeeks([.success([lesson("old", day: a, from: 480)]), .success([lesson("new", day: a, from: 480)])])
            s.provider = p
            let screen = TimetableLoad()
            let first = Task { await screen.load({ await s.lessons(week: a) }, stillShown: { true }) }
            await p.asked[0].wait()
            let second = Task { await screen.load({ await s.lessons(week: a) }, stillShown: { true }) }
            await p.asked[1].wait()
            #expect(screen.loading && screen.lessons.isEmpty)
            if newerFirst {
                p.gates[1].release()
                _ = await second.value
                #expect(screen.lessons.map(\.id) == ["new"] && !screen.loading)
                p.gates[0].release()
                #expect(await first.value == nil, "the older one doesn't land")
            } else {
                p.gates[0].release()
                #expect(await first.value == nil, "the older one doesn't land")
                #expect(screen.loading && screen.lessons.isEmpty, "still loading: no empty day shown as free or failed")
                p.gates[1].release()
                _ = await second.value
            }
            #expect(screen.lessons.map(\.id) == ["new"] && !screen.loading)
        }

        @Test("an attachment downloaded for the previous account isn't written into the cache")
        func lateAttachmentAfterLogout() async throws {
            let gate = Gate()
            let (s, a) = heldStore(gate)
            let file = Firka.Attachment(id: "late1", name: "a.pdf", url: URL(string: "https://x.test/a.pdf")!)
            let got = Task { try? await s.download(file) }
            await a.reached.wait()
            s.logout()
            gate.release()
            #expect(await got.value == nil)
            let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("attachments/late1")
            #expect(!FileManager.default.fileExists(atPath: dir.path))
        }

        @Test("a new account's sync runs during the old one's")
        func firstSyncDuringOldOne() async throws {
            let gate = Gate()
            let (s, a) = heldStore(gate)
            let old = Task { await s.refresh() }
            await a.reached.wait()
            var b = FakeKreta()
            b.grades = [gradeJSON("b1", 2, 100)]
            Stub.start(b.reply)
            await s.signedIn(testToken(access: "accB", user: "masik"))
            #expect(s.data.grades.map(\.id) == ["b1"], "B's own sync, not skipped because A's was loading")
            gate.release()
            await old.value
            #expect(s.data.grades.map(\.id) == ["b1"] && s.data.studentName != "A")
            #expect(!s.loading)
        }

        @Test("an earlier term arriving after the switch isn't B's")
        func lateTermAfterSwitch() async throws {
            let sa = neptun("a")
            Stub.start(Self.student(grade: 5).reply)
            let s = AppStore()
            await s.signedIn(neptun: sa)
            let gate = Gate()
            let a = Self.student(grade: 5), b = Self.student(grade: 2)
            Stub.start { r in  // A's requests (its token) wait for the gate, B's are answered
                guard r.value(forHTTPHeaderField: "Authorization") == "Bearer \(sa.accessToken)" else { return b.reply(r) }
                var reply = a.reply(r)
                reply.until = { gate.isOpen }
                return reply
            }
            let late = Task { await s.courses(semester: earlier) }
            try await Stub.waitForRequest()
            await s.signedIn(neptun: neptun("b"))
            gate.release()
            _ = await late.value
            #expect((await s.courses(semester: earlier) ?? []).compactMap(\.number) == [2])
        }

        /// A (an earlier term's first download) held while B (a pull-to-refresh of it) is answered: A's answer comes last.
        @Test("an older term answer doesn't replace a newer one",
              arguments: ["result", "failure", "cancelled"])
        func termAnswersOutOfOrder(_ late: String) async throws {
            Stub.start(Self.student(grade: 5).reply)
            let s = AppStore()
            await s.signedIn(neptun: neptun("a"))
            let gateA = Gate(), gateB = Gate(), seen = Counter(), old = Self.student(grade: 5), new = Self.student(grade: 2)
            let isTerm = { @Sendable (r: URLRequest, term: String) in
                r.url!.path.hasSuffix("/TakenSubjects") && r.url!.query?.contains("request.termId=\(term)") == true
            }
            Stub.start { r in
                if isTerm(r, "t1") {
                    let n = seen.next()
                    if n == 0 && late == "failure" { return .init(status: 500, body: "", until: { gateA.isOpen }) }
                    var reply = FakeNeptun().reply(r)
                    reply.until = { (n == 0 ? gateA : gateB).isOpen }
                    return reply
                }
                // the results: A's (released last) are the old ones, 5; B's the new ones, 2
                return (gateA.isOpen ? old : new).reply(r)
            }
            let a = Task { await s.courses(semester: earlier) }
            try await Stub.waitForRequest { isTerm($0, "t1") }
            let b = Task { await s.courses(semester: earlier, refresh: true) }
            try await Stub.waitForRequest { r in Stub.requests.filter { isTerm($0, "t1") }.count >= 2 }
            gateB.release()
            #expect((await b.value ?? []).compactMap(\.number) == [2], "B: the refresh")
            if late == "cancelled" { a.cancel() }
            gateA.release()
            let shownA = await a.value
            if late != "cancelled" { #expect((shownA ?? []).compactMap(\.number) == [2], "A answers with the newer result, not its own") }
            #expect((await s.courses(semester: earlier) ?? []).compactMap(\.number) == [2], "the cache keeps B's")
            // another term loads on its own meanwhile
            let other = Semester(id: "t0", name: "2025/26/1", current: false)
            #expect((await s.courses(semester: other) ?? []).compactMap(\.number) == [5])
            #expect((await s.courses(semester: earlier) ?? []).compactMap(\.number) == [2])
        }

        /// Term t1's downloads, call by call: each held until its gate opens, then its grade (nil: HTTP 500; 0: no courses).
        /// Release one at a time and await its answer: the results asked after it are that call's.
        private func scriptTerm(_ calls: [(gate: Gate, grade: Int?)]) -> Box<Int> {
            let seen = Counter(), answering = Box(0)
            Stub.start { r in
                if r.url!.path.hasSuffix("/TakenSubjects") && r.url!.query?.contains("request.termId=t1") == true {
                    let call = calls[seen.next()]
                    guard call.grade != nil else { return .init(status: 500, body: "", until: { call.gate.isOpen }) }
                    var f = FakeNeptun()
                    if call.grade == 0 { f.subjects = "[]" }  // 0: a term with no courses
                    var reply = f.reply(r)
                    reply.until = { call.gate.isOpen }
                    return reply
                }
                return Self.student(grade: answering.value).reply(r)
            }
            return answering
        }
        private nonisolated static func t1Requests() -> Int {
            Stub.requests.filter { $0.url!.path.hasSuffix("/TakenSubjects") && $0.url!.query?.contains("request.termId=t1") == true }.count
        }

        /// A: the term's older download (a first load, or a refresh); B: a newer refresh of it. The older one answering
        /// first may stand as the last good until the newer one lands; the newest data that came stays in the cache.
        @Test("out-of-order term downloads keep the newest data",
              arguments: ["older first, newer good", "older first, newer fails", "last good, newer fails, older good"])
        func termOrderings(_ order: String) async throws {
            Stub.start(Self.student(grade: 5).reply)
            let s = AppStore()
            await s.signedIn(neptun: neptun("a"))
            let lastGood = order.hasPrefix("last good")
            let seed = Gate(), a = Gate(), b = Gate()
            seed.release()
            let newerGrade: Int? = order.hasSuffix("newer good") ? 2 : nil
            let answering = scriptTerm((lastGood ? [(seed, 3)] : []) + [(a, 4), (b, newerGrade)])
            if lastGood {
                answering.value = 3
                #expect(await s.courses(semester: earlier)?.compactMap(\.number) == [3], "the last good")
            }
            let older = Task { await s.courses(semester: earlier, refresh: lastGood) }
            try await Stub.waitForRequest { _ in Self.t1Requests() == (lastGood ? 2 : 1) }
            let newer = Task { await s.courses(semester: earlier, refresh: true) }
            try await Stub.waitForRequest { _ in Self.t1Requests() == (lastGood ? 3 : 2) }
            func cached() async -> [Int]? { await s.courses(semester: earlier)?.compactMap(\.number) }
            if lastGood {
                b.release()
                #expect(await newer.value == nil, "the newer refresh failed")
                #expect(await cached() == [3], "the last good stays meanwhile")
                answering.value = 4; a.release()
                #expect(await older.value?.compactMap(\.number) == [4], "the older one is newer than the last good: it stands")
                #expect(await cached() == [4])
            } else {
                answering.value = 4; a.release()
                #expect(await older.value?.compactMap(\.number) == [4], "the older one is the first: it stands as the last good")
                #expect(await cached() == [4])
                answering.value = newerGrade ?? 4; b.release()
                #expect(await newer.value?.compactMap(\.number) == newerGrade.map { [$0] }, "the newer refresh's own answer")
                #expect(await cached() == [newerGrade ?? 4], "the newer one's data, or the last good when it failed")
            }
        }

        @Test("a cancelled term refresh keeps the last good data",
              arguments: ["cancelled", "logout"])
        func termRefreshAbandoned(_ how: String) async throws {
            Stub.start(Self.student(grade: 5).reply)
            let s = AppStore()
            await s.signedIn(neptun: neptun("a"))
            let seed = Gate(), held = Gate(), next = Gate()
            seed.release(); next.release()
            let answering = scriptTerm([(seed, 3), (held, 4), (next, 1)])
            answering.value = 3
            #expect(await s.courses(semester: earlier)?.compactMap(\.number) == [3])
            let refresh = Task { await s.courses(semester: earlier, refresh: true) }
            try await Stub.waitForRequest { _ in Self.t1Requests() == 2 }
            if how == "cancelled" { refresh.cancel() } else { s.logout() }
            answering.value = 4; held.release()
            #expect(await refresh.value == nil, "\(how): no answer to show")
            if how == "cancelled" {
                #expect(await s.courses(semester: earlier)?.compactMap(\.number) == [3], "the last good stays")
            } else {
                Stub.start(Self.student(grade: 5).reply)
                await s.signedIn(neptun: neptun("b"))
                _ = scriptTerm([(next, 1)])
                let fresh = await s.courses(semester: earlier)?.compactMap(\.number)
                #expect(fresh != [3] && fresh != [4], "the previous account's term isn't the next one's")
                #expect(Self.t1Requests() == 1, "downloaded for the new account")
            }
        }

        /// The grades screen's other term (TermLoads over the store): what it shows, not just what the store keeps.
        @Test("a failed term refresh keeps the last download",
              arguments: ["empty", "courses", "none"])
        func termScreenRefreshFails(_ before: String) async throws {
            Stub.start(Self.student(grade: 5).reply)
            let s = AppStore()
            await s.signedIn(neptun: neptun("a"))
            let open = Gate()
            open.release()
            let answering = scriptTerm((before == "none" ? [] : [(open, before == "empty" ? 0 : 3)]) + [(open, nil)])
            answering.value = 3
            let screen = TermLoads()
            if before != "none" { await screen.load("t1") { await s.courses(semester: self.earlier) } }
            await screen.load("t1") { await s.courses(semester: self.earlier, refresh: true) }
            let shown = screen.screen("t1")
            switch before {
            case "empty": #expect(shown == TermScreen(empty: "Nincs tárgy ebben a félévben.", problem: TermScreen.staleText))
            case "courses": #expect(shown.courses.compactMap(\.number) == [3] && shown.empty == nil && shown.problem == TermScreen.staleText)
            default: #expect(shown == TermScreen(problem: "Nem sikerült betölteni ezt a félévet."))
            }
        }

        /// A: the screen's first load of an uncached earlier term; B: a pull-to-refresh while A waits.
        @Test("term screen with out-of-order downloads",
              arguments: ["newer fails, older good", "newer good, older fails", "another term meanwhile", "another account meanwhile"])
        func termScreenOrderings(_ order: String) async throws {
            Stub.start(Self.student(grade: 5).reply)
            let s = AppStore()
            await s.signedIn(neptun: neptun("a"))
            let a = Gate(), b = Gate()
            let answering = scriptTerm([(a, order == "newer good, older fails" ? nil : 4), (b, order == "newer good, older fails" ? 2 : nil)])
            let screen = TermLoads()
            let older = Task { await screen.load("t1") { await s.courses(semester: self.earlier) } }
            try await Stub.waitForRequest { _ in Self.t1Requests() == 1 }
            #expect(screen.screen("t1") == TermScreen(loading: true) && !screen.needsLoad("t1"), "A waits")
            func numbers(_ id: String = "t1") -> [Int] { screen.screen(id).courses.compactMap(\.number) }
            switch order {
            case "newer fails, older good", "newer good, older fails":
                let newer = Task { await screen.load("t1") { await s.courses(semester: self.earlier, refresh: true) } }
                try await Stub.waitForRequest { _ in Self.t1Requests() == 2 }
                if order.hasPrefix("newer fails") {
                    b.release(); await newer.value
                    #expect(screen.screen("t1") == TermScreen(problem: "Nem sikerült betölteni ezt a félévet."), "B failed, nothing yet: retry")
                    answering.value = 4; a.release(); await older.value
                    #expect(numbers() == [4] && screen.screen("t1").problem == TermScreen.staleText,
                            "A's courses as the last good, still said that the refresh failed")
                    #expect(await s.courses(semester: earlier)?.compactMap(\.number) == [4], "returning: from the cache")
                } else {
                    answering.value = 2; b.release(); await newer.value
                    #expect(screen.screen("t1") == TermScreen(courses: screen.screen("t1").courses) && numbers() == [2])
                    a.release(); await older.value
                    #expect(numbers() == [2] && screen.screen("t1").problem == nil, "A's late failure leaves B's courses, no problem")
                    #expect(await s.courses(semester: earlier)?.compactMap(\.number) == [2], "returning: from the cache")
                }
                #expect(!screen.needsLoad("t1"), "returning: nothing to download again")
            case "another term meanwhile":
                let t0 = Semester(id: "t0", name: "2025/26/1", current: false)
                answering.value = 3
                await screen.load("t0") { await s.courses(semester: t0) }
                #expect(numbers("t0") == [3] && screen.screen("t1") == TermScreen(loading: true))
                answering.value = 4; a.release(); await older.value
                #expect(numbers("t1") == [4] && numbers("t0") == [3], "each under its own term")
                #expect(!screen.needsLoad("t1") && !screen.needsLoad("t0"))
            default:
                s.logout()
                Stub.start(Self.student(grade: 5).reply)
                await s.signedIn(neptun: neptun("b"))
                answering.value = 4; a.release(); await older.value
                #expect(screen.screen("t1") == TermScreen(loading: true) && screen.needsLoad("t1"),
                        "the previous account's answer isn't shown; the new one downloads its own")
            }
        }

        @Test("account data doesn't carry over to the next account")
        func accountContentVsDeviceSettings() async {
            let saved = (HiddenLessons.shared.rules, Renames.shared.subjects, Renames.shared.teachers,
                         UserDefaults.standard.object(forKey: Pref.serverPush), UserDefaults.standard.object(forKey: Pref.rounding(2)))
            defer {
                (HiddenLessons.shared.rules, Renames.shared.subjects, Renames.shared.teachers) = (saved.0, saved.1, saved.2)
                UserDefaults.standard.set(saved.3, forKey: Pref.serverPush)
                UserDefaults.standard.set(saved.4, forKey: Pref.rounding(2))
            }
            let s = store()
            await s.refresh()
            func setUp() {
                HiddenLessons.shared.rules = [HideRule(.subject, for: lesson("x", day: Date(), from: 600))]
                Renames.shared.subjects = ["matematika": "Matek"]
                Renames.shared.teachers = ["Kovács Anna": "Anna néni"]
                UserDefaults.standard.set(true, forKey: Pref.serverPush)
            }
            setUp()
            s.surpriseGrades = false
            UserDefaults.standard.set(0.6, forKey: Pref.rounding(2))
            await s.signedIn(testToken(access: "again", user: "diak"))
            #expect(HiddenLessons.shared.rules.count == 1 && Renames.shared.subjects.count == 1, "the same account keeps them")
            #expect(UserDefaults.standard.bool(forKey: Pref.serverPush))

            await s.signedIn(testToken(access: "other", user: "masik"))
            #expect(HiddenLessons.shared.rules.isEmpty && Renames.shared.subjects.isEmpty && Renames.shared.teachers.isEmpty)
            #expect(!UserDefaults.standard.bool(forKey: Pref.serverPush), "the server polls the previous account")
            #expect(!s.surpriseGrades && UserDefaults.standard.double(forKey: Pref.rounding(2)) == 0.6, "the device's own settings")

            Renames.shared.subjects = ["matematika": "Másik"]
            s.logout()
            #expect(HiddenLessons.shared.rules.count == 1 && Renames.shared.subjects == ["matematika": "Matek"] && UserDefaults.standard.bool(forKey: Pref.serverPush),
                    "the first account is back with its own")
            s.logout()
            #expect(HiddenLessons.shared.rules.isEmpty && Renames.shared.subjects.isEmpty && !UserDefaults.standard.bool(forKey: Pref.serverPush))
        }

        @Test("a login the Keychain couldn't keep says so instead of looking saved for good")
        func keychainWriteFails() async {
            let previous = testToken(access: "original", user: "first")
            previous.save()
            var old = Snapshot()
            old.studentName = "Original"
            old.save()
            TestFault.keychainWrites = true
            defer { TestFault.keychainWrites = false }
            Stub.start(FakeKreta().reply)
            let s = AppStore()
            await s.signedIn(testToken(access: "new", user: "masik"))
            #expect(Token.load()?.username == previous.username && s.provider is KretaProvider, "keep the last durable account")
            #expect(s.error == AppStore.notSaved)
            Stub.start(FakeNeptun().reply)
            await s.signedIn(neptun: neptun("a"))
            #expect(NeptunSession.load() == nil && s.error == AppStore.notSaved)
            let restarted = AppStore()
            #expect(restarted.provider is KretaProvider && restarted.data.studentName == "Original")
        }

        @Test("a restored cache rejects a foreign owner and drops invalid lesson durations")
        func cacheOwnerAndDurations() {
            var token = testToken()
            token.loginID = UUID()
            token.save()
            var snapshot = Snapshot()
            snapshot.ownerID = UUID()
            let start = Date()
            snapshot.lessons = [Lesson(id: "bad", start: start, end: start), Lesson(id: "ok", start: start, end: start.addingTimeInterval(60))]
            snapshot.save(widget: false)
            #expect(Snapshot.load() == nil)
            snapshot.ownerID = token.loginID
            snapshot.save(widget: false)
            #expect(Snapshot.load()?.lessons.map(\.id) == ["ok"])
        }

        @Test("an early v2 cache still opens; a broken one doesn't")
        func oldV2Cache() throws {
            var s = Snapshot()
            s.studentName = "Nagy László"
            s.grades = try grades(gradeJSON("g1", 5, 100))
            s.messageList = [Message(id: "p1", title: "Régi üzenet", date: .now, html: "szia")]
            s.updated = Date()
            s.save(widget: false)
            var json = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: Snapshot.file)) as? [String: Any])
            for key in ["university", "courses", "semesters", "exams"] { json[key] = nil }  // f87d6f8 wrote none of these
            try JSONSerialization.data(withJSONObject: json).write(to: Snapshot.file)
            let old = try #require(Snapshot.load(), "the first v2 shape")
            #expect(old.grades.map(\.id) == ["g1"] && old.messageList.map(\.id) == ["p1"] && !old.university && old.courses.isEmpty)

            s.university = true
            s.save(widget: false)
            #expect(Snapshot.load()?.university == true, "today's file round-trips")

            try Data(#"{"studentName": 5}"#.utf8).write(to: Snapshot.file)
            #expect(Snapshot.load() == nil, "a broken file isn't read as an empty one")
        }

        @Test("an unwritable cache keeps the last good one")
        func cacheWriteFails() async throws {
            let old = cachedSnapshot()
            let s = store(cache: old)
            TestFault.cacheWrites = true
            defer { TestFault.cacheWrites = false }
            #expect(await Background.run() == false)
            await s.refresh()
            #expect(s.data.grades.count == 2, "shown now")
            #expect(s.error == AppStore.cacheNotSaved && !s.syncFailed, "the download itself was fine (#257)")
            #expect(Snapshot.load()?.grades.isEmpty == true && Snapshot.load()?.studentName == "Nagy László", "the last good file")
        }

        @Test("timetable weeks from the last sync")
        func syncedWeeksDecide() async {
            let w0 = Date().startOfWeek.adding(days: -7), w1 = w0.adding(days: 7), w2 = w1.adding(days: 7)
            let p = FakeProvider()
            p.weeks = [w0: [lesson("net0", day: w0, from: 600)], w1: [lesson("net1", day: w1, from: 600)], w2: [lesson("net2", day: w2, from: 600)]]
            Token.delete()
            let s = AppStore()
            s.provider = p
            s.data.lessons = [lesson("c0", day: w0, from: 600), lesson("c1", day: w1, from: 600)]
            s.data.updated = w0.adding(days: 6)  // Sunday of the week before
            s.data.syncedWeeks = [w0, w1]
            #expect(await s.lessons(week: w1).map(\.id) == ["c1"], "Monday: this week came with Sunday's sync")
            #expect(await s.lessons(week: w2).map(\.id) == ["net2"])
            s.data.syncedWeeks = [w0]  // w1 failed in the last sync
            #expect(await s.lessons(week: w1).map(\.id) == ["net1"], "tried again")
        }

        @Test("university averages don't reveal hidden grades")
        func hiddenInSummary() throws {
            Token.delete()
            let s = AppStore()
            func course(_ id: String, _ n: Int) -> Grade {
                Grade(id: id, date: .now, recorded: .now, subject: Subject(id: id, raw: id), kind: .other, value: .grade, number: n, credit: 5)
            }
            s.data.university = true
            s.data.courses = [course("t2/a", 5)]
            s.data.grades = s.data.courses
            s.data.updated = Date()
            s.surpriseGrades = true  // only grades from now on are surprises
            s.data.courses.append(course("t2/b", 2))
            s.data.grades = s.data.courses
            #expect(s.hiddenGrades.map(\.id) == ["t2/b"])
            #expect(CreditAverages(s.forSummary(s.data.courses)).average == 5, "the hidden 2 would show as 3.5")
            #expect(!s.isHidden(course("t1/old", 4)), "another term's grade: not in the ones to flip, so never hidden")
            s.reveal(try s.hiddenGrades.at(0))
            #expect(CreditAverages(s.forSummary(s.data.courses)).average == 3.5)
        }

        // MARK: Release check: a failed save on B's login keeps A whole, for both school systems

        enum Kind: String, CaseIterable { case kreta, neptun }

        /// A logged in on `kind`, with a grade, a message and a lesson saved for the app and the widget.
        private func accountA(_ kind: Kind) -> AppStore {
            Token.delete(); NeptunSession.delete()
            let login = UUID()
            switch kind {
            case .kreta: var t = testToken(access: "accA", user: "diakA"); t.loginID = login; t.save()
            case .neptun: var n = neptun("a"); n.loginID = login; n.save()
            }
            var a = Snapshot()
            a.ownerID = login
            a.university = kind == .neptun
            a.studentName = "A diák"
            a.grades = [Grade(id: "gA", date: .now, recorded: .now, subject: Subject(id: "s", raw: "matematika"), kind: .midYear, value: .grade, number: 5)]
            a.messageList = [Message(id: "pA", title: "A üzenete", date: .now, html: "x")]
            a.lessons = [lesson("lA", day: Date().startOfDay, from: 23 * 60 + 58)]
            a.updated = Date().addingTimeInterval(-3600)
            a.save()
            return AppStore()
        }

        private func widgetSubjects() -> [String] {
            WidgetData.decode(try? Data(contentsOf: Shared.widgetFile)).lessons.map(\.subject)
        }

        @Test("a failed login save keeps the previous account",
              arguments: [(Kind.kreta, Kind.kreta), (.kreta, .neptun), (.neptun, .neptun), (.neptun, .kreta)])
        func failedSaveKeepsA(from: Kind, to: Kind) async {
            defer { TestFault.keychainWrites = false }
            let s = accountA(from)
            #expect(s.data.studentName == "A diák")
            Stub.start { _ in .init(status: 503, body: "") }  // nothing B could download either
            TestFault.keychainWrites = true
            let ok = switch to {
            case .kreta: await s.signedIn(testToken(access: "accB", user: "diakB"))
            case .neptun: await s.signedIn(neptun: neptun("b"))
            }
            TestFault.keychainWrites = false
            #expect(!ok && s.error == AppStore.notSaved)
            #expect(s.data.studentName == "A diák" && s.data.grades.map(\.id) == ["gA"] && s.data.messageList.map(\.id) == ["pA"])
            #expect((from == .kreta ? s.provider is KretaProvider : s.provider is NeptunProvider), "A's session in use")
            switch from {
            case .kreta: #expect(Token.load()?.accessToken == "accA" && NeptunSession.load() == nil)
            case .neptun: #expect(Token.load() == nil && NeptunSession.load()?.cookies["rt"] == "a")
            }
            let restarted = AppStore()
            #expect(restarted.data.studentName == "A diák" && restarted.data.grades.map(\.id) == ["gA"])
            #expect(widgetSubjects() == ["Matematika"], "A's lesson in the widget")
            #expect(Snapshot.load()?.studentName == "A diák", "what the background task starts from")
        }

        @Test("a login from before loginID still opens")
        func legacyLoginWithoutID() async {
            Token.delete(); NeptunSession.delete()
            testToken(access: "old", user: "regi").save()  // no loginID
            var a = Snapshot()
            a.studentName = "Régi"
            a.updated = Date()
            a.save()  // no ownerID
            let s = AppStore()
            #expect(s.data.studentName == "Régi" && s.provider is KretaProvider)
            Stub.start { _ in .init(status: 503, body: "") }
            #expect(await s.signedIn(testToken(access: "new", user: "uj")))
            #expect(s.data.studentName.isEmpty && Token.load()?.loginID != nil && Snapshot.load() == nil)
        }

        @Test("a KRÉTA code exchange that finishes as Mégse is tapped logs nobody in")
        func cancelledCodeExchange() async throws {
            Token.delete(); NeptunSession.delete()
            let gate = Gate()
            Stub.start { r in r.url?.path == "/connect/token" ? .init(body: grantJSON(access: "late", idToken: jwt(user: "kesei")), until: { gate.isOpen }) : .init() }
            let s = AppStore()
            let login = Task { try await s.login(code: "c", pkce: PKCE()) }
            try await Stub.waitForRequest { $0.url?.path == "/connect/token" }
            gate.release()
            // the main actor held while the answer arrives: the cancel finds the exchange done, the login not yet saved
            func hold() { Thread.sleep(forTimeInterval: 0.5) }
            hold()
            login.cancel()
            _ = try? await login.value
            #expect(Token.load() == nil && !s.loggedIn)
        }

        @Test("a failed first university sync shows university tabs, and the login survives a restart")
        func neptunRestartAfterFailedFirstSync() async {
            Token.delete()
            Stub.start { _ in .init(status: 503, body: "") }
            let s = AppStore()
            #expect(await s.signedIn(neptun: neptun("a")))
            #expect(s.data.updated == nil && s.data.university, "university tabs before any sync succeeded")
            let restarted = AppStore()
            #expect(restarted.provider is NeptunProvider && restarted.data.university && restarted.loggedIn)
        }

        @Test("an earlier term is kept for the launch, and a pull to refresh downloads it again")
        func earlierTermManualRefresh() async {
            Token.delete()
            Stub.start(Self.student(grade: 3).reply)
            let s = AppStore()
            await s.signedIn(neptun: neptun("a"))
            #expect((await s.courses(semester: earlier) ?? []).compactMap(\.number) == [3])
            Stub.start(Self.student(grade: 5).reply)  // a result entered later
            #expect((await s.courses(semester: earlier) ?? []).compactMap(\.number) == [3], "kept for the launch")
            #expect((await s.courses(semester: earlier, refresh: true) ?? []).compactMap(\.number) == [5])
        }

        @Test("an unknown details answer keeps the last result",
              arguments: [(#"{"other":true}"#, true), (#"{"subjectResult":{"resultValue":"x"}}"#, true), (#"{"subjectResult":{}}"#, true),
                          (#"{"subjectResult":{"other":true}}"#, true), (#"{"subjectResult":{"resultName":"   "}}"#, true),
                          (#"{"subjectResult":{"resultName":"\t"}}"#, true), (#"{"subjectResult":{"resultName":"\n"}}"#, true),
                          (#"{"subjectResult":null}"#, false)])
        func unknownDetailsKeepTheGrade(details: String, kept: Bool) async throws {
            Token.delete()
            var fake = FakeNeptun()
            fake.results = ["s1": #"{"resultValue":5,"resultName":"Jeles","passed":true}"#]
            Stub.start(fake.reply)
            let s = AppStore()
            await s.signedIn(neptun: neptun("a"))
            let before = try #require(s.data.grades.first { $0.subject.id == "s1" })
            #expect(before.number == 5)
            fake.details = details
            Stub.start(fake.reply)
            await s.refresh()
            let saved = try #require(Snapshot.load())
            for data in [s.data, saved, AppStore().data] {
                let g = data.courses.first { $0.subject.id == "s1" }
                if kept {
                    #expect(g?.number == 5 && g?.passed == true && abs((g?.date ?? .distantPast).timeIntervalSince(before.date)) < 1  // the cache keeps whole seconds
                            && data.grades.contains { $0.id == before.id })
                } else {
                    #expect(g != nil && g?.number == nil && !data.grades.contains { $0.id == before.id }, "the contract's null: no result now")
                }
            }
        }

        @Test("an inbox that never loaded stays a baseline")
        func inboxNeverLoaded() async throws {
            let old = cachedSnapshot()
            var fake = FakeKreta()
            fake.fail = ["postaladaelemek"]
            let s = store(cache: old, fake)
            await s.refresh()
            #expect(s.error == nil)
            #expect(!s.data.messageSources.contains("p"))
        }

        @Test("a failed timetable week keeps the rest of the sync",
              arguments: [[0], [7], [0, 7]])
        func weekFails(_ offsets: [Int]) async {
            let monday = Date().startOfWeek
            let failed = Set(offsets.map { monday.adding(days: $0) }), all: Set = [monday, monday.adding(days: 7)]
            var old = cachedSnapshot("Régi")
            old.lessons = all.sorted().map { lesson("cached-\($0.timeIntervalSince(monday) > 0 ? 1 : 0)", day: $0, from: 480) }
            old.syncedWeeks = all
            var fake = FakeKreta()
            fake.lessons = all.sorted().enumerated().map { lessonJSON("new-\($0.offset)", start: $0.element.addingTimeInterval(9 * 3600)) }
            fake.failWeeks = failed
            let s = store(cache: old, fake)
            await s.refresh()
            let index = { (w: Date) in w == monday ? 0 : 1 }
            #expect(s.data.studentName == "Nagy László" && s.data.grades.map(\.id) == ["g1", "g2"], "the rest of the sync is applied")
            #expect(Set(s.data.lessons.map(\.id)) == Set(all.map { failed.contains($0) ? "cached-\(index($0))" : "new-\(index($0))" }))
            #expect(s.data.syncedWeeks == all.subtracting(failed) && Snapshot.load()?.syncedWeeks == all.subtracting(failed))
            #expect(all.allSatisfy { s.isLoaded(week: $0) == !failed.contains($0) })

            Stub.start(FakeKreta(lessons: fake.lessons).reply)  // back online
            for w in failed {
                #expect(await s.lessons(week: w).map(\.id) == ["new-\(index(w))"])
                #expect(s.isLoaded(week: w))
            }
        }

        @Test("an empty week is free, a missing one unknown")
        func emptyWeek() async {
            let monday = Date().startOfWeek
            let s = store()
            await s.refresh()
            #expect(s.data.lessons.isEmpty && s.isLoaded(week: monday) && s.isLoaded(week: monday.adding(days: 7)))
            #expect(!s.isLoaded(week: monday.adding(days: 14)))
        }

        @Test("offline start shows cached weeks")
        func offlineStartup() async {
            let monday = Date().startOfWeek
            var old = cachedSnapshot("Régi")
            old.lessons = [lesson("cached", day: monday, from: 480)]
            old.syncedWeeks = [monday, monday.adding(days: 7)]
            let s = store(cache: old)
            Stub.start { _ in .init(status: 503, body: "") }  // KRÉTA can't be reached
            await s.refresh()
            #expect(s.error != nil && s.data.lessons.map(\.id) == ["cached"])
            #expect(s.isLoaded(week: monday))
            #expect(await s.lessons(week: monday.adding(days: 14)).isEmpty)
            #expect(!s.isLoaded(week: monday.adding(days: 14)), "an empty day there is unknown, not free")
        }

        @Test("the student and the grades both failing fail the sync, which keeps everything as it was")
        func hardFailure() async {
            let old = cachedSnapshot("Régi")
            var fake = FakeKreta()
            fake.fail = ["Ertekelesek", "TanuloAdatlap"]
            let s = store(cache: old, fake)
            await s.refresh()
            #expect(s.error == "A szerver hibát jelzett (500). Próbáld újra később.")
            #expect(s.data.studentName == "Régi" && Snapshot.load()?.studentName == "Régi")
        }

        @Test("AUD-012 the grades failing, or one unreadable, stop only the grades: the last good ones stay, marked, and are no news", arguments: [true, false])
        func gradesFailAlone(server: Bool) async throws {
            var fake = FakeKreta()
            let s = store(fake)
            await s.refresh()
            #expect(s.data.grades.count == 2 && s.data.failed.isEmpty)
            let before = s.data
            fake.absences = [absenceRow]
            if server { fake.fail = ["Ertekelesek"] } else { fake.grades.append(gradeJSON("g3", 4, 100).replacingOccurrences(of: #""SzamErtek":4"#, with: #""SzamErtek":"négy""#)) }
            Stub.start(fake.reply)
            await s.refresh()
            #expect(s.error == nil && !s.syncFailed && s.data.failed == ["grades"], "\(s.error ?? "") \(s.data.failed)")
            #expect(s.data.grades.map(\.id) == before.grades.map(\.id) && s.data.absences.count == 1, "the rest went on")
            #expect(s.hiddenGrades.isEmpty && Snapshot.load()?.failed == ["grades"])
            let news = news(before, s.data)
            #expect(!news.contains { ["grades", "edited"].contains($0.id) }, "\(news.map(\.title))")
            // back, with a new one: that one is news, once
            fake.fail = []
            fake.grades = [gradeJSON("g1", 5, 100), gradeJSON("g2", 3, 100), gradeJSON("g3", 4, 100)]
            Stub.start(fake.reply)
            await s.refresh()
            #expect(s.data.failed.isEmpty && s.hiddenGrades.map(\.id) == ["g3"])
        }

        @Test("AUD-012 a first sync whose grades fail: the rest is there, the grades never \"none\"; their first download is a baseline, not news")
        func firstSyncWithoutGrades() async throws {
            var fake = FakeKreta()
            fake.fail = ["Ertekelesek"]
            fake.absences = [absenceRow]
            let s = store(fake)
            await s.refresh()
            #expect(s.error == nil && s.data.studentName == "Nagy László" && s.data.absences.count == 1)
            #expect(s.data.grades.isEmpty && !s.data.loadedHistory.contains("grades"))
            #expect(ListState.status("grades", data: s.data, loading: false, syncFailed: s.syncFailed) == .failed)
            let before = try #require(Snapshot.load())
            fake.fail = []
            Stub.start(fake.reply)
            await s.refresh()
            #expect(s.data.grades.count == 2 && s.hiddenGrades.isEmpty, "a year's grades aren't surprises")
            let news = news(before, s.data)
            #expect(!news.contains { $0.id == "grades" }, "\(news.map(\.title))")
        }

        @Test("AUD-012 the student's own page failing alone keeps the name")
        func studentFailsAlone() async {
            var fake = FakeKreta()
            let s = store(fake)
            await s.refresh()
            fake.fail = ["TanuloAdatlap"]
            fake.grades.append(gradeJSON("g3", 4, 100))
            Stub.start(fake.reply)
            await s.refresh()
            #expect(s.error == nil && s.data.studentName == "Nagy László" && s.data.schoolName == "Teszt Gimnázium" && s.data.grades.count == 3)
        }

        @Test("AUD-005 \"Később\": the saved data with the reason, and the login page back only when asked for, also after a relaunch")
        func postponedLogin() async {
            let old = cachedSnapshot("Régi")
            let s = store(cache: old)
            let refused: (URLRequest) -> Stub.Reply = { _ in .init(status: 401, body: "") }
            Stub.start(refused)
            await s.refreshIfStale()
            #expect(s.needsReauth && !s.loginPostponed)
            s.postponeLogin()
            #expect(!s.needsReauth && s.loginPostponed && s.data.studentName == "Régi")
            #expect(s.syncFailed && s.error == AppStore.loginExpired, "every list says it's from before")
            await s.refreshIfStale()
            _ = await s.lessons(week: Date().startOfWeek.adding(days: 28))
            #expect(!s.needsReauth, "not by itself")
            #expect(s.error == AppStore.loginExpired)
            await s.refresh()
            #expect(s.needsReauth, "a refresh the student asked for")
            s.postponeLogin()

            let next = AppStore()  // opened again
            #expect(next.loginPostponed && next.error == AppStore.loginExpired && next.syncFailed)
            await next.refreshIfStale()
            #expect(!next.needsReauth)
            Stub.start(FakeKreta().reply)  // the session is good after all
            await next.refresh()
            #expect(!next.loginPostponed && next.error == nil && !next.syncFailed && !next.needsReauth)
            #expect(!AppStore().loginPostponed)
        }

        @Test("an expired login asks to log in again instead of showing an error")
        func reauth() async {
            let s = store()
            Stub.start { _ in .init(status: 401, body: "") }
            await s.refresh()
            #expect(s.needsReauth && s.error == nil)
        }

        @Test("a fresh cache isn't downloaded again")
        func refreshIfStale() async {
            let c = cachedSnapshot("Friss", age: 60)
            let s = store(cache: c)
            await s.refreshIfStale()
            #expect(Stub.requests.isEmpty)
            var newer = c
            newer.studentName = "Háttérben frissült"
            newer.updated = Date()
            newer.save(widget: false)
            await s.refreshIfStale()
            #expect(s.data.studentName == "Háttérben frissült" && Stub.requests.isEmpty)
        }

        @Test("a clock set ahead and back again: a sync stamped in the future isn't a fresh one")
        func clockSetBack() async {
            let s = store(cache: cachedSnapshot("Jövőbeli", age: -86_400))
            await s.refreshIfStale()
            #expect(!Stub.requests.isEmpty)
        }

        @Test("back in the app, the saved file is read only if it is another one than the last time")
        func unchangedFileNotRead() async {
            let c = cachedSnapshot("Friss", age: 60)
            let s = store(cache: c)
            let before = Snapshot.loads
            await s.refreshIfStale()
            await s.refreshIfStale()
            #expect(Snapshot.loads == before, "read at the launch already")
            var newer = c
            newer.updated = Date()
            newer.save(widget: false)
            await s.refreshIfStale()
            await s.refreshIfStale()
            #expect(Snapshot.loads == before + 1)
        }

        @Test("the open app schedules the background refresh by the lessons it has, without reading the saved file")
        func scheduledFromTheStore() {
            let soon = Date().addingTimeInterval(300)
            var data = Snapshot()
            data.lessons = [Lesson(id: "l", start: soon, end: soon.addingTimeInterval(2700), subject: Subject(id: "m", raw: "matematika"))]
            let loads = Snapshot.loads
            Background.schedule(data)
            #expect(Snapshot.loads == loads)
            #expect(Background.lastRequested == soon, "the next lesson's start")

            let s = store(cache: cachedSnapshot("Friss", age: 60))
            var newer = data
            (newer.updated, newer.ownerID, newer.generation) = (Date(), s.data.ownerID, s.data.generation + 1)
            newer.lessons[0].start = Date(timeIntervalSince1970: (soon.timeIntervalSince1970 - 60).rounded())  // the file keeps whole seconds
            newer.save(widget: false)
            s.scheduleRefresh()
            #expect(Background.lastRequested == newer.lessons[0].start, "a background sync's timetable, saved since")
        }

        @Test("a background refresh reads the saved file once, and again only when it was replaced meanwhile")
        func backgroundReadsOnce() async throws {
            _ = store(cache: cachedSnapshot())
            let loads = Snapshot.loads
            #expect(await Background.run(serverSends: { false }))
            #expect(Snapshot.loads == loads + 1)
            #expect(await Background.run(serverSends: {
                await MainActor.run {
                    var opened = Snapshot.load()
                    opened?.starredMessageIDs = ["p1"]
                    opened?.save(widget: false)
                }
                return false
            }))
            #expect(Snapshot.load()?.starredMessageIDs == ["p1"], "marked while it downloaded")
        }

        @Test("what the store saved itself isn't read back; what a background sync saved before that still is")
        func ownFileNotRead() async throws {
            var fake = FakeKreta()
            fake.inbox = [inboxJSON(1, read: false)]
            let s = store(cache: nil, fake)
            await s.refresh()
            let synced = Snapshot.loads
            await s.refreshIfStale()
            #expect(Snapshot.loads == synced, "after a sync")
            s.markMessageRead("p1")
            s.toggleMessageStar("p1")
            await s.refreshIfStale()
            #expect(Snapshot.loads == synced, "nor for or after a message's mark")
            #expect(Snapshot.load()?.readMessageIDs == ["p1"] && Snapshot.load()?.starredMessageIDs == ["p1"] && Snapshot.load()?.grades.count == 2)
            s.toggleMessageStar("p1")

            var newer = try #require(Snapshot.load())
            newer.studentName = "Háttérben"
            newer.generation += 1
            newer.save(widget: false)
            s.toggleMessageStar("p1")  // written over a file the store hasn't seen
            await s.refreshIfStale()
            #expect(s.data.studentName == "Háttérben" && s.data.starredMessageIDs == ["p1"])
        }

        @Test("a saved file that couldn't be read is read the next time, though it is the same one")
        func unreadableFileReadLater() async throws {
            let c = cachedSnapshot("Régi", age: 60)
            let s = store(cache: c)
            var newer = c
            newer.studentName = "Újabb"
            newer.updated = Date()
            newer.save(widget: false)
            let file = Snapshot.file.path
            try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: file)
            await s.refreshIfStale()
            #expect(s.data.studentName == "Régi")
            try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: file)
            await s.refreshIfStale()
            #expect(s.data.studentName == "Újabb")
        }

        @Test("#195a a background sync saved after a failed one in front: its data, no failed sync left; an unrelated error stays")
        func backgroundSuccessClearsFailure() async {
            let c = cachedSnapshot("Régi")
            let s = store(cache: c)
            s.provider = ScriptedWeeks([])  // offline in front
            await s.refresh()
            #expect(s.syncFailed && s.error != nil)
            var newer = c
            newer.studentName = "Háttérben"
            newer.updated = Date()
            newer.generation = c.generation + 1
            newer.failed = ["homework"]  // a partial success
            newer.save(widget: false)
            await s.refreshIfStale()  // under five minutes old: adopted, nothing downloaded
            #expect(s.data.studentName == "Háttérben" && !s.syncFailed && s.error == nil)
            #expect(HomeLogic.sources(s.data, syncFailed: s.syncFailed, freshness: .fresh, now: Date()).first { $0.name == "Jegyek" }?.state == .fresh)
            s.error = "Nem sikerült betölteni az órarendet."  // a week of its own: not the sync's
            newer.generation += 1
            newer.save(widget: false)
            await s.refreshIfStale()
            #expect(s.error == "Nem sikerült betölteni az órarendet.")
        }

        @Test("#189a trusted weeks: today's sync or a week downloaded today; not yesterday's sync nor a failed week's copy")
        func trustedWeeks() async {
            let now = Date(), week = now.startOfWeek
            var c = Snapshot()
            c.updated = now.adding(days: -1)
            c.syncedWeeks = [week, week.adding(days: 7)]
            let s = store(cache: c)
            let fake = FakeProvider()
            s.provider = fake
            #expect(s.trustedWeeks(at: now).isEmpty, "yesterday's sync, today's failed")
            s.data.updated = now
            s.data.syncedWeeks = [week.adding(days: 7)]
            #expect(s.trustedWeeks(at: now) == [week.adding(days: 7)], "this week failed: its copy isn't")
            fake.weeks[week] = []
            _ = await s.lessons(week: week)  // recovery: downloaded on its own
            #expect(s.trustedWeeks(at: now).contains(week))
            let far = week.adding(days: 35)
            _ = await s.lessons(week: far)
            #expect(s.trustedWeeks(at: now).contains(far), "a week of its own, downloaded today")
        }

        @Test("logout forgets the token, the cache and the seen grades")
        func logout() async {
            let s = store()
            await s.refresh()
            s.logout()
            #expect(!s.loggedIn && Token.load() == nil && Snapshot.load() == nil)
            #expect(s.data.grades.isEmpty && s.data.updated == nil)
            #expect(!FileManager.default.fileExists(atPath: Shared.widgetFile.path))
            await s.refresh()
            #expect(s.data.updated == nil, "no client, no sync")
        }

        @Test("logging in with another account starts clean; the same account keeps its data")
        func accountSwitch() async {
            let s = store()
            await s.refresh()
            Stub.start { _ in .init(status: 500, body: "") }  // the sync after login fails: what's left is what was kept
            await s.signedIn(testToken(access: "same", user: "diak"))
            #expect(s.data.grades.count == 2)
            await s.signedIn(testToken(access: "other", user: "masik"))
            #expect(s.data.grades.isEmpty && Snapshot.load() == nil)
            #expect(Token.load()?.username == "masik" && s.loggedIn && !s.needsReauth)
        }

        @Test("university login keeps the Neptun session")
        func universityLogin() async throws {
            let session = neptun("x")
            let s = store()
            Stub.start(FakeNeptun().reply)
            await s.signedIn(neptun: session)
            #expect(s.provider is NeptunProvider && Token.load() == nil && NeptunSession.load()?.accessToken == session.accessToken)
            #expect(s.data.university && s.data.schoolName == "Teszt" && s.data.courses.count == 3)
            #expect(AppStore.savedProvider() is NeptunProvider, "the next launch and the background task find it")
            s.logout()
            #expect(NeptunSession.load() == nil && AppStore.savedProvider() is KretaProvider && !s.data.university, "the first account comes forward")
            s.logout()
            #expect(AppStore.savedProvider() == nil && !s.loggedIn)
        }

        // MARK: #117 the next school day past a break: Saturday 19 December 2026, lessons 14–18, the next week empty

        private let breakNow = budapest(2026, 12, 19, 22, 34)
        private let dec28 = budapest(2026, 12, 28), jan4 = budapest(2027, 1, 4)

        private func breakStore(_ p: FakeProvider) async -> AppStore {
            let monday = budapest(2026, 12, 14)
            p.snapshot.lessons = (0..<5).map { lesson("l\($0)", day: monday.adding(days: $0), from: 480) }
            p.snapshot.syncedWeeks = [monday, monday.adding(days: 7)]
            let s = store()
            s.provider = p
            await s.refresh()
            return s
        }

        private func searched(_ s: AppStore) async {
            s.searchAhead(from: breakNow)
            await s.aheadTask?.value
        }

        @Test("#117 past a break the weeks download one at a time up to the first with a lesson, once; Home and the timetable agree")
        func searchAhead() async {
            let p = FakeProvider()
            p.weeks[jan4] = [lesson("j", day: jan4, from: 480), lesson("j2", day: jan4.adding(days: 1), from: 480)]
            let s = await breakStore(p)
            #expect(s.ahead(after: breakNow) == .unknown(budapest(2026, 12, 27)), "before: known to the 27th, nothing more said")
            #expect(await s.lessons(week: dec28).isEmpty, "the timetable showed 28 December–3 January on its own")
            s.searchAhead(from: breakNow)
            s.searchAhead(from: breakNow)  // Home and the timetable both ask
            #expect(s.ahead(after: breakNow) == .searching(budapest(2027, 1, 3)))
            await s.aheadTask?.value
            #expect(p.weekCalls == [dec28, jan4], "one request a week, the timetable's week not again")
            let next = TimetableNav.Ahead.lesson(budapest(2027, 1, 4, 8))
            #expect(s.ahead(after: breakNow) == next)
            #expect(s.ahead(after: budapest(2026, 12, 19)) == next, "the timetable's Saturday")
            #expect(HomeLogic.lessonFree(s.data.lessons, now: breakNow, isHidden: { _ in false }, ahead: s.ahead(after: breakNow)) == next,
                    "Home")
            await searched(s)  // a tab switch, a redraw
            #expect(p.weekCalls.count == 2, "not again")
            #expect(s.data.lessons.allSatisfy { $0.start < dec28 } && !s.data.syncedWeeks.contains(jan4),
                    "the weeks found stay out of the saved sync")
        }

        @Test("#248 a break's range follows its weeks: downloaded, one failed (its copy still shown), recovered; yesterday's whole sync still counts; no request of its own")
        func breakRangeFollowsWeeks() async {
            let names = (0..<14).map { i in
                Lesson(id: "w\(i)", kind: .event, start: budapest(2026, 12, 21).adding(days: i), end: budapest(2026, 12, 21).adding(days: i), name: "Téli szünet (Nem órarendi nap)")
            }
            let p = FakeProvider(), weeks: Set = [budapest(2026, 12, 14), budapest(2026, 12, 21), dec28, jan4]
            p.snapshot.lessons = [lesson("a", day: budapest(2026, 12, 18), from: 480), lesson("b", day: jan4, from: 480)] + names
            p.snapshot.syncedWeeks = weeks
            let s = store()
            s.provider = p
            await s.refresh()
            #expect(s.schoolBreaks.map(\.range) == ["December 21. – január 3."])
            p.snapshot.syncedWeeks = weeks.subtracting([dec28])
            await s.refresh()
            #expect(s.schoolBreaks.allSatisfy { $0.range == nil } && s.schoolBreaks.contains { $0.contains(budapest(2026, 12, 30)) },
                    "the failed week's copy is no proof, but still there: \(s.schoolBreaks.map(\.range))")
            #expect(p.weekCalls.isEmpty, "nothing downloaded for it")
            p.weeks[dec28] = names.filter { $0.start >= dec28 }
            _ = await s.lessons(week: dec28)
            #expect(s.schoolBreaks.map(\.range) == ["December 21. – január 3."], "recovered")
            p.snapshot.syncedWeeks = weeks
            await s.refresh()
            s.data.updated = Date().adding(days: -1)
            #expect(s.schoolBreaks.map(\.range) == ["December 21. – január 3."], "offline the next day: every week was downloaded, as for the next school day (#117)")
        }

        @Test("#201 Órarend opened straight after school searches past the break from now, not from midnight; Home agrees")
        func searchAheadFromNow() async {
            let p = FakeProvider()
            p.weeks[jan4] = [lesson("j", day: jan4, from: 480)]
            let s = await breakStore(p)  // Friday 18 December's last lesson 8:00–8:45, the next week empty
            let friday = budapest(2026, 12, 18), after = friday.addingTimeInterval(14 * 3600)
            setenv("FIRKA_TIMETABLE_ENTRY_NOW", ISO8601DateFormatter().string(from: after), 1)
            defer { unsetenv("FIRKA_TIMETABLE_ENTRY_NOW") }
            #expect(TimetableNav.entryClock(now: Date()) == after, "Órarend's clock is the instant, its day the day")
            s.searchAhead(from: friday)
            s.searchAhead(from: friday.addingTimeInterval(524 * 60))
            #expect(s.aheadSearch == nil, "from midnight or 8:44 the morning's lesson is still ahead: nothing to search")
            #expect(TimetableNav.weekToSearch(now: friday.addingTimeInterval(525 * 60), ahead: s.ahead(after: friday.addingTimeInterval(525 * 60), search: false))
                    == dec28, "at its end exactly: the week after the empty one")
            s.searchAhead(from: TimetableNav.entryClock(now: Date()))
            await s.aheadTask?.value
            let next = TimetableNav.Ahead.lesson(budapest(2027, 1, 4, 8))
            #expect(s.ahead(after: after) == next, "the teaching day found")
            #expect(HomeLogic.lessonFree(s.data.lessons, now: after, isHidden: { _ in false }, ahead: s.ahead(after: after)) == next, "Home")
        }

        @Test("#117 every week empty: four past next week, then only what is known")
        func searchAheadLimit() async {
            let p = FakeProvider()
            let s = await breakStore(p)
            await searched(s)
            #expect(p.weekCalls == (0..<4).map { dec28.adding(days: 7 * $0) })
            #expect(s.ahead(after: breakNow) == .unknown(budapest(2027, 1, 24)))
        }

        @Test("#117 a week that fails ends the search: nothing assumed past it, no retry on a redraw; a refresh starts over")
        func searchAheadFails() async {
            let p = FakeProvider()
            p.weeks[jan4] = [lesson("j", day: jan4, from: 480)]
            p.failWeeks = [dec28]
            let s = await breakStore(p)
            await searched(s)
            #expect(p.weekCalls == [dec28], "not past the missing week")
            #expect(s.ahead(after: breakNow) == .failed(budapest(2026, 12, 27)))
            #expect(s.error == nil, "#122 not as a failed timetable: the break's message says it")
            await searched(s)
            #expect(p.weekCalls == [dec28], "no retry loop")
            p.failWeeks = []
            await s.refresh()  // Újrapróbálás, pull to refresh, back in the foreground
            #expect(s.ahead(after: breakNow) == .unknown(budapest(2026, 12, 27)))
            await searched(s)
            #expect(p.weekCalls == [dec28, dec28, jan4])
            #expect(s.ahead(after: breakNow) == .lesson(budapest(2027, 1, 4, 8)))
        }

        @Test("#117 a sync or another account while searching: the old search says nothing more, a new one starts over",
              arguments: ["refresh", "account"])
        func searchAheadInterrupted(_ meanwhile: String) async {
            let p = FakeProvider(), held = Gate()
            p.weeks[jan4] = [lesson("j", day: jan4, from: 480)]
            let s = await breakStore(p)
            p.weekGate = held
            s.searchAhead(from: breakNow)
            await until(3) { !p.weekCalls.isEmpty }
            if meanwhile == "refresh" { await s.refresh() } else { s.logout() }
            held.release()
            await s.aheadTask?.value
            #expect(p.weekCalls == [dec28], "the old search went no further")
            if meanwhile == "account" {
                #expect(s.ahead(after: breakNow) == nil && s.loadedWeeks.isEmpty, "nothing of the previous account's")
                return
            }
            #expect(s.ahead(after: breakNow) != .searching(budapest(2026, 12, 27)), "no search left hanging")
            await searched(s)
            #expect(s.ahead(after: breakNow) == .lesson(budapest(2027, 1, 4, 8)), "the new one")
        }

        @Test("the store works with any provider")
        func anyProvider() async throws {
            let p = FakeProvider()
            p.snapshot.studentName = "Nagy László"
            p.snapshot.lessons = [lesson("x", day: Date().startOfWeek, from: 600)]
            p.snapshot.messageList = [Message(id: "m1", title: "Vizsga", date: .now, html: "eleje")]
            p.bodies["m1"] = "teljes szöveg"
            let far = Date().startOfWeek.adding(days: 21)
            p.weeks[far] = [lesson("far", day: far, from: 600)]
            let s = store()
            s.provider = p
            await s.refresh()
            #expect(p.fetches == 1 && s.data.studentName == "Nagy László" && s.data.lessons.map(\.id) == ["x"])
            #expect(await s.lessons(week: far).map(\.id) == ["far"])
            #expect(try await s.fullMessage("m1") == "teljes szöveg")
            #expect(s.data.messages.first?.html == "teljes szöveg")
        }

        // MARK: #120–#122 the search and the timetable asking for the same weeks; a sync meanwhile; a recovered gap

        /// The break's synced weeks as the last sync left them (no sync needed), with `p` for every other week.
        private func breakCache(_ p: SchoolProvider) -> AppStore {
            let monday = budapest(2026, 12, 14)
            var c = Snapshot()
            c.lessons = (0..<5).map { lesson("l\($0)", day: monday.adding(days: $0), from: 480) }
            c.syncedWeeks = [monday, monday.adding(days: 7)]
            c.updated = breakNow
            let s = store(cache: c)
            s.provider = p
            return s
        }

        @Test("#120 the timetable opens the week the search is about to download: both get its lessons, one download")
        func searchMeetsTimetableWeek() async {
            let monday = lesson("m", day: jan4, from: 480)
            let p = ScriptedWeeks(Array(repeating: .success([]), count: 3))
            p.byWeek = [jan4: [monday]]
            let s = breakCache(p)
            s.searchAhead(from: breakNow)
            await p.asked[0].wait()  // the search: 28 December, held
            let screen = TimetableLoad()
            let shown = Task { await screen.load({ await s.lessons(week: self.jan4) }, stillShown: { true }) }
            await p.asked[1].wait()  // the timetable: 4 January, held
            p.gates[0].release()  // 28 December: empty
            await until(0.5) { p.requested.count == 3 }  // the search's own 4 January, if it asks again
            p.gates[1].release()  // the timetable's answer first
            _ = await shown.value
            p.gates[2].release()
            await s.aheadTask?.value
            #expect(screen.lessons.map(\.id) == ["m"] && !screen.loading, "the week shows its lesson, not an empty week")
            #expect(s.cachedLessons(week: jan4).map(\.id) == ["m"])
            #expect(s.ahead(after: breakNow) == .lesson(budapest(2027, 1, 4, 8)))
            #expect(p.requested == [dec28, jan4], "the search shared the timetable's download")
        }

        @Test("#120 the timetable opens the week the search is downloading: it shares that download, the search goes on")
        func timetableMeetsSearchWeek() async {
            let p = ScriptedWeeks(Array(repeating: .success([]), count: 3))
            p.byWeek = [jan4: [lesson("m", day: jan4, from: 480)]]
            let s = breakCache(p)
            s.searchAhead(from: breakNow)
            await p.asked[0].wait()  // the search: 28 December, held
            let shown = Task { await s.lessons(week: self.dec28) }  // the timetable on 28 December
            await until(0.5) { p.requested.count == 2 }  // its own download, if it asks again
            p.gates[0].release()  // the search's answer first: a good empty week
            await until { s.loadedWeeks.contains(self.dec28) || s.ahead(after: self.breakNow) == .failed(budapest(2026, 12, 27)) }
            p.gates[1].release(); p.gates[2].release()
            #expect(await shown.value.isEmpty)
            await s.aheadTask?.value
            #expect(s.ahead(after: breakNow) == .lesson(budapest(2027, 1, 4, 8)), "a good download is no failed search")
            #expect(p.requested == [dec28, jan4], "28 December downloaded once")
        }

        @Test("#121 an answer from before a sync isn't cached after it: a lesson, an empty week or a failure",
              arguments: ["lesson", "empty", "failure"])
        func staleSearchAnswer(_ answer: String) async {
            let p = FakeProvider(), held = Gate()
            let s = await breakStore(p)
            switch answer {
            case "lesson": p.weeks[dec28] = [lesson("old", day: dec28, from: 480)]
            case "empty": p.weeks[dec28] = []
            default: p.failWeeks = [dec28]
            }
            p.weekGate = held
            s.searchAhead(from: breakNow)
            await until { !p.weekCalls.isEmpty }
            await s.refresh()  // the sync: this and next week only
            held.release()
            await s.aheadTask?.value
            #expect(!s.loadedWeeks.contains(dec28), "28 December from before the sync isn't the new data's")
            #expect(s.cachedLessons(week: dec28).isEmpty)
            #expect(s.ahead(after: breakNow, search: false) == .unknown(budapest(2026, 12, 27)))
            #expect(s.error == nil && !s.needsReauth, "nor its failure")
        }

        @Test("#122 a gap downloaded later ends the search's failure and the search goes on; the failure isn't another week's or the timetable's")
        func recoveredSearchGap() async {
            let p = FakeProvider()
            p.weeks[jan4] = [lesson("j", day: jan4, from: 480)]
            p.failWeeks = [dec28]
            let s = await breakStore(p)
            await searched(s)
            #expect(s.ahead(after: breakNow) == .failed(budapest(2026, 12, 27)))
            #expect(s.error == nil, "a failed look ahead isn't a failed timetable: the break's message says it")
            let feb1 = budapest(2027, 2, 1)
            #expect(await s.lessons(week: feb1).isEmpty)
            #expect(s.ahead(after: feb1) == .unknown(budapest(2027, 2, 7)), "another week's message has nothing to do with the gap")
            p.failWeeks = []
            #expect(await s.lessons(week: dec28).isEmpty, "the timetable opens 28 December again: a good empty week")
            await s.aheadTask?.value
            await searched(s)  // back to Home
            #expect(s.error == nil)
            #expect(s.ahead(after: breakNow) == .lesson(budapest(2027, 1, 4, 8)))
            #expect(p.weekCalls == [dec28, feb1, dec28, jan4], "on from the gap, once")
        }

        @Test("#124 a search after a sync downloads the week itself, not through a download from before the sync")
        func searchAfterSyncOwnDownload() async {
            let p = FakeProvider(), held = Gate()
            p.weeks[jan4] = [lesson("j", day: jan4, from: 480)]
            let s = await breakStore(p)
            p.weekGate = held
            s.searchAhead(from: breakNow)
            await until { p.weekCalls.count == 1 }  // 28 December, held
            await s.refresh()
            let old = s.aheadTask
            s.searchAhead(from: breakNow)  // Home after the sync, the old download still out
            let new = s.aheadTask
            await until(0.5) { p.weekCalls.count == 2 }  // its own 28 December, if it asks
            held.release()
            await old?.value
            await new?.value
            #expect(s.ahead(after: breakNow) == .lesson(budapest(2027, 1, 4, 8)), "not a failure: the old answer is no answer")
            #expect(p.weekCalls == [dec28, dec28, jan4])
        }

        @Test("#125 a shared timetable download cancelled by leaving the week isn't a failed search: it asks once itself")
        func cancelledSharedDownload() async {
            let p = ScriptedWeeks([.success([]), .failure(CancellationError()), .success([]), .success([])])
            p.byWeek = [jan4: [lesson("m", day: jan4, from: 480)]]
            let s = breakCache(p)
            s.searchAhead(from: breakNow)
            await p.asked[0].wait()  // the search: 28 December, held
            let shown = Task { await s.lessons(week: self.jan4) }  // the timetable on 4 January
            await p.asked[1].wait()
            p.gates[0].release()  // 28 December empty: the search joins the timetable's 4 January
            await until { s.ahead(after: self.breakNow) == .searching(budapest(2027, 1, 3)) }
            p.gates[1].release()  // the timetable left the week: its download cancelled
            _ = await shown.value
            await until(0.5) { p.requested.count == 3 }
            p.gates[2].release(); p.gates[3].release()
            await s.aheadTask?.value
            #expect(s.ahead(after: breakNow) == .lesson(budapest(2027, 1, 4, 8)))
            #expect(p.requested == [dec28, jan4, jan4], "4 January once more, by the search; no loop")
        }

        @Test("timetable weeks: this and next week from the cache, others downloaded once")
        func weeks() async throws {
            let monday = Date().startOfWeek
            var c = Snapshot()
            c.lessons = [lesson("cached", day: monday, from: 480)]
            c.updated = Date()
            c.syncedWeeks = [monday, monday.adding(days: 7)]
            var fake = FakeKreta()
            fake.lessons = [lessonJSON("far", start: monday.adding(days: 21).addingTimeInterval(8 * 3600))]
            let s = store(cache: c, fake)
            #expect(await s.lessons(week: monday).map(\.id) == ["cached"])
            #expect(await s.lessons(week: monday.adding(days: 7)).isEmpty)
            #expect(Stub.requests.isEmpty)
            #expect(await s.lessons(week: monday.adding(days: 21)).map(\.id) == ["far"])
            #expect(await s.lessons(week: monday.adding(days: 21)).map(\.id) == ["far"])
            #expect(Stub.requests.count == 1)
        }

        @Test("an old week's cache is downloaded again")
        func weeksFromOldCache() async throws {
            let monday = Date().startOfWeek
            var c = Snapshot()
            c.lessons = [lesson("old", day: monday.adding(days: -7), from: 480)]
            c.updated = monday.adding(days: -5)
            c.syncedWeeks = [monday.adding(days: -7), monday]
            var fake = FakeKreta()
            fake.lessons = [lessonJSON("next", start: monday.adding(days: 7).addingTimeInterval(8 * 3600))]
            let s = store(cache: c, fake)
            #expect(await s.lessons(week: monday.adding(days: -7)).map(\.id) == ["old"])
            #expect(Stub.requests.isEmpty)
            #expect(await s.lessons(week: monday.adding(days: 7)).map(\.id) == ["next"])
        }

        @Test("hiding or renaming tells the server at once")
        func lessonsChangedSyncsServer() async throws {
            setenv("FIRKA_PUSH_SERVER", "https://push.test:8446", 1)
            UserDefaults.standard.set(true, forKey: Pref.serverPush)
            defer { unsetenv("FIRKA_PUSH_SERVER"); UserDefaults.standard.removeObject(forKey: Pref.serverPush) }
            let s = store()
            s.lessonsChanged()
            try await Stub.waitForRequest { $0.url?.path == "/api/prefs" }
            #expect(Stub.requests.contains { $0.url?.path == "/api/prefs" && $0.httpMethod == "PUT" })
        }

        @Test("settings a demo left in the simulator aren't the unit tests': the login stays, and no demo starts")
        func leftSettings() {
            #expect(testToken().save())
            setenv("FIRKA_DEMO", "1", 1)
            setenv("FIRKA_HIDE_ALL", "1", 1)
            FirkaApp.forgetLeftSettings()
            let s = AppStore()
            #expect(s.loggedIn && !s.isDemo && Token.load() != nil && s.data.grades.isEmpty)
            #expect(!ProcessInfo.processInfo.environment.keys.contains { $0.hasPrefix("FIRKA_") })
        }

        @Test("a week load error clears on the next good load")
        func weekError() async {
            let monday = Date().startOfWeek
            let s = store()
            Stub.start { _ in .init(status: 500, body: "") }
            #expect(await s.lessons(week: monday.adding(days: 28)).isEmpty)
            #expect(s.error == "Nem sikerült betölteni az órarendet.")
            Stub.start(FakeKreta().reply)
            _ = await s.lessons(week: monday.adding(days: 35))
            #expect(s.error == nil)
            Stub.start { _ in .init(status: 401, body: "") }
            _ = await s.lessons(week: monday.adding(days: 42))
            #expect(s.needsReauth)
        }

        @Test("attachments download once under a safe name")
        func attachment() async throws {
            let s = store()
            Stub.start { r in r.url?.path.hasSuffix("/77") == true ? .init(body: "%PDF-1.4") : .init(status: 404, body: "") }
            let a = Attachment(kreta: Csatolmany(azonosito: 77, fajlNev: "../Hírlevél.pdf"))
            let file = try await s.download(a)
            #expect(file.lastPathComponent == ".._Hírlevél.pdf" && file.deletingLastPathComponent().lastPathComponent == "77")
            #expect(try String(contentsOf: file, encoding: .utf8) == "%PDF-1.4")
            #expect(try await s.download(a) == file && Stub.requests.count == 1, "the second open comes from the cache")
            await #expect(throws: KretaError.self) { try await s.download(Attachment(kreta: Csatolmany(azonosito: 78, fajlNev: "x.pdf"))) }
            s.logout()
            #expect(!FileManager.default.fileExists(atPath: file.path), "logout clears downloaded files")
        }

        @Test("a message's full text is downloaded once and kept")
        func fullMessage() async throws {
            var c = Snapshot()
            c.updated = Date()
            let s = store(cache: c)
            #expect(try await s.fullMessage("p1") == "Teljes szöveg")
            #expect(try await s.fullMessage("p1") == "Teljes szöveg")
            #expect(Stub.paths() == ["/api/v1/kommunikacio/postaladaelemek/1"])
            #expect(Snapshot.load()?.messageBodies?["p1"] == "Teljes szöveg")
            #expect(try await s.fullMessage("n5") == nil, "notice-board items have their full text already")
        }

        @Test("a message's full text that can't be downloaded is an error to show, not silence")
        func fullMessageFails() async throws {
            var c = Snapshot()
            c.updated = Date()
            var fake = FakeKreta()
            fake.fail = ["uzenet"]
            let s = store(cache: c, fake)
            await #expect(throws: (any Error).self) { try await s.fullMessage("p1") }
        }

        @Test("#39 the debug Live Activity log keeps only the newest entries")
        func liveActivityLogIsBounded() async {
            let saved = UserDefaults.standard.object(forKey: Pref.liveActivity)
            UserDefaults.standard.set(false, forKey: Pref.liveActivity)
            defer { UserDefaults.standard.set(saved, forKey: Pref.liveActivity) }
            for _ in 0..<(LessonLive.askedLimit + 20) { await LessonLive.sync([], canStart: false) }
            #expect(LessonLive.asked.count <= LessonLive.askedLimit)
        }
    }
}
