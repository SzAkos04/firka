import Foundation
import Testing
import WebKit
@testable import Firka

// Regression tests for the 2026-12 release audit: each test names its finding (#n).

let absenceRow = #"{"Uid":"77","Tantargy":\#(subjectJSON),"Datum":"2025-11-09T23:00:00Z","IgazolasAllapota":"Igazolt"}"#
let homeworkRow = #"{"Uid":"h1","Tantargy":\#(subjectJSON),"FeladasDatuma":"2026-11-20T08:00:00Z","HataridoDatuma":"2026-11-25T08:00:00Z"}"#
let testRow = #"{"Uid":"t1","Datum":"2026-11-26T08:00:00Z","BejelentesDatuma":"2026-11-20T08:00:00Z","Tantargy":\#(subjectJSON),"Temaja":"Törtek"}"#

@Suite("Audit: notifications")
struct AuditNotifierTests {
    let now = budapest(2026, 11, 23, 7)

    func snapshot(_ edit: (inout Snapshot) throws -> Void) rethrows -> Snapshot {
        var s = Snapshot()
        s.studentName = "Nagy László"
        s.messageSources = ["n", "f", "p"]
        s.updated = now
        try edit(&s)
        return s
    }

    func changes(_ old: Snapshot, _ new: Snapshot) -> [Notifier.Alert] {
        Notifier.changes(old: old, new: new, now: now, enabled: { _ in true }, surprise: true, isHidden: { _ in false })
    }

    @Test("#22 a list that never loaded is a baseline on its first download, not news")
    func neverLoadedListIsABaseline() throws {
        let old = snapshot { $0.failed = ["absences", "homework", "tests"] }
        let new = try snapshot {
            $0.absences = try absences("[\(absenceRow)]")
            $0.homework = try homework("[\(homeworkRow)]")
            $0.tests = try announcedTests("[\(testRow)]")
        }
        #expect(changes(old, new).map(\.id) == [], "\(changes(old, new))")
        // loaded before (empty, verified): a new one is news
        #expect(Set(changes(snapshot { _ in }, new).map(\.id)) == ["absences", "homework", "tests"])
    }

    @Test("#23 a message source that came back empty keeps its ids as the baseline")
    func oneEmptySourceKeepsItsBaseline() throws {
        let p1 = try inbox("[\(inboxJSON(1))]"), n1 = try notices(#"[{"Uid":"1","Cim":"Kirándulás","ErvenyessegKezdete":"2026-11-10T08:00:00Z"}]"#)
        let first = snapshot { $0.messageList = p1 + n1 }
        var second = snapshot { $0.messageList = n1 }
        second.keepBaseline(from: first)
        var third = snapshot { $0.messageList = p1 + n1 }
        third.keepBaseline(from: second)
        #expect(changes(second, third).isEmpty, "p1 is back, not new: \(changes(second, third))")
    }

    @Test("#24 a lesson id used on two days: each day's occurrence is compared on its own")
    func reusedLessonIDs() {
        let today = budapest(2026, 11, 23), tomorrow = today.adding(days: 1)
        let old = snapshot { $0.lessons = [lesson("a", day: today, from: 600, substitute: "T")] }
        let new = snapshot { $0.lessons = [lesson("a", day: today, from: 600, substitute: "T"), lesson("a", day: tomorrow, from: 480, substitute: "T")] }
        #expect(changes(old, new).map(\.id) == ["substituted"])
        let cancelledOld = snapshot { $0.lessons = [lesson("a", day: today, from: 600, cancelled: true)] }
        let cancelledNew = snapshot { $0.lessons = [lesson("a", day: today, from: 600, cancelled: true), lesson("a", day: tomorrow, from: 480, cancelled: true)] }
        #expect(changes(cancelledOld, cancelledNew).map(\.id) == ["cancelled"])
    }
}

@Suite("Audit: grades and absences from odd values")
struct AuditGradeTests {
    func grade(_ id: String, _ n: Int?, weight: Int?, value: Grade.Value = .grade, day: Int = 1) -> Grade {
        let d = budapest(2026, 10, day)
        return Grade(id: id, date: d, recorded: d, subject: Subject(id: "m", raw: "matek"), kind: .midYear, value: value,
                     number: n, weight: weight)
    }

    @Test("#10 a huge weight in a reveal note doesn't trap on Int overflow")
    func revealHugeWeight() {
        let note = grade("b", 2, weight: 5_000_000_000_000_000_000, day: 2).revealNote(previous: [grade("a", 5, weight: 100)], rounding: Rounding())
        #expect(note != nil)
        let pct = grade("p", 1, weight: nil, value: .percent, day: 2).revealNote(previous: [grade("q", .max, weight: nil, value: .percent)], rounding: Rounding())
        #expect(pct != nil)
    }

    @Test("#27 only 1–5 grades with a weight of 0 or more count in averages")
    func invalidGradesStayOut() {
        #expect([grade("a", 6, weight: 100)].average == nil)
        #expect([grade("a", 5, weight: 100), grade("b", 1, weight: -50, day: 2)].average == 5)
        #expect([grade("a", 5, weight: 100), grade("b", 0, weight: 100, day: 2)].average == 5)
        #expect([grade("a", 5, weight: 100), grade("b", 7, weight: 100, day: 2)].runningAverage.map(\.value) == [5])
        #expect([grade("a", 4, weight: 100), grade("b", 9, weight: 100, day: 2)].overallRunning.map(\.value) == [4, 4])
        #expect([grade("a", 4, weight: 100), grade("b", 9, weight: -1, day: 2)].average(adding: [WhatIf(2)]) == 3)
        #expect([grade("a", 6, weight: nil, day: 1)].average == nil, "not even as the fallback")
        #expect(grade("a", 6, weight: 100).level == nil)
    }

    @Test("#11 huge lateness minutes don't trap the absences screen")
    func hugeLateness() throws {
        let late = #"{"Uid":"%@","Tantargy":\#(subjectJSON),"Datum":"2025-11-09T23:00:00Z","IgazolasAllapota":"Igazolt","KesesPercben":5000000000000000000,"Tipus":{"Nev":"keses"}}"#
        let all = try absences("[\(late.replacingOccurrences(of: "%@", with: "1")),\(late.replacingOccurrences(of: "%@", with: "2"))]")
        #expect(AbsenceStats(all).lateMinutes >= 0)
        #expect(AbsenceFilter.bySubject(all).first?.lateMinutes ?? 0 >= 0)
        #expect(all.allSatisfy { $0.late }, "still lateness")
    }

    @Test("#12 a stored weekly rule with an impossible weekday reads without a crash")
    func oddWeekday() throws {
        let rules = try JSONDecoder().decode([HideRule].self, from: Data(#"[{"kind":"weekly","subject":"Matek","weekday":0,"slot":"2"}]"#.utf8))
        #expect(rules[0].summary.contains("2. óra"))
    }
}

@Suite("Audit: calendar export")
@MainActor struct AuditCalendarTests {
    let monday = budapest(2026, 12, 7)
    let cal = FakeCalendars()
    let defaults = UserDefaults(suiteName: "audit-calendar-\(UUID())")!

    @Test("#8 a copy is a copy across weeks: one in a failed week still protects the other")
    func copiesAcrossWeeks() {
        let key = String(repeating: "a", count: 32)
        let a = CalendarPlan.Event(id: "1", key: key, title: "Matek", start: monday.adding(days: 1), end: monday.adding(days: 1).addingTimeInterval(2700), room: nil)
        let b = CalendarPlan.Event(id: "2", key: key, title: "Matek", start: monday.adding(days: 8), end: monday.adding(days: 8).addingTimeInterval(2700), room: nil)
        let p = CalendarPlan.plan(want: [], have: [a, b], verified: [DateInterval(start: monday.adding(days: 7), end: monday.adding(days: 14))])
        #expect(p.remove.isEmpty && p.ambiguous == 2, "\(p)")
    }

    @Test("#17 granting full access turns the export on with no warning; refusing says why")
    func askingForAccess() async {
        cal.access = .notAsked
        let e = CalendarExport(backend: cal, defaults: defaults)
        #expect(await e.askAndEnable() == nil && e.enabled)
        cal.access = .notAsked
        cal.grant = false
        #expect(await e.askAndEnable() == CalendarExport.noAccess && !e.enabled)
    }

    @Test("#38 removal reaches events exported more than two years ago")
    func removeOldEvents() {
        let e = CalendarExport(backend: cal, defaults: defaults)
        _ = e.refresh([.init(start: monday, lessons: [lesson("a", day: monday.adding(days: 1), from: 480)], loaded: true)])
        let id = defaults.string(forKey: Pref.calendarID)!
        let old = Date().adding(days: -731)
        cal.events[id]!.append(.init(id: "old", key: String(repeating: "b", count: 32), title: "Régi", start: old, end: old.addingTimeInterval(2700), room: nil))
        #expect(e.remove() == nil)
        #expect(cal.events[id]!.filter { $0.key != nil }.isEmpty, "\(cal.events[id]!)")
    }
}

@Suite("Audit: login, Neptun and screen states")
@MainActor struct AuditLogicTests {
    @Test("#29 a refused or broken OAuth redirect ends the login with an error")
    func oauthDenied() throws {
        let base = "https://mobil.e-kreta.hu/ellenorzo-student/prod/oauthredirect"
        #expect(Kreta.redirectOutcome(URL(string: "https://idp.e-kreta.hu/Account/Login?code=c1&state=s")!, state: "s") == nil, "not the redirect: go on")
        #expect(try Kreta.redirectOutcome(URL(string: base + "?code=c1&state=s")!, state: "s")?.get() == "c1")
        for q in ["?error=access_denied&state=s", "?state=s", "?code=c1&state=other", "?code=c1"] {
            guard case .failure? = Kreta.redirectOutcome(URL(string: base + q)!, state: "s") else { Issue.record("\(q) must fail"); continue }
        }
    }

    @Test("#31 only cookies whose path covers the API are taken")
    func cookiePaths() throws {
        let uni = Institution(name: "Teszt", web: URL(string: "https://uni.neptun.test/")!, api: URL(string: "https://uni.neptun.test/api/")!)
        func cookie(_ value: String, path: String) -> HTTPCookie {
            HTTPCookie(properties: [.name: "rt", .value: value, .domain: "uni.neptun.test", .path: path])!
        }
        let s = NeptunLogin.session(storage: ["access_token": "a"], cookies: [cookie("good", path: "/api/"), cookie("other", path: "/unrelated/")],
                                    institution: uni)
        #expect(s?.cookies["rt"] == "good")
        let root = NeptunLogin.session(storage: ["access_token": "a"], cookies: [cookie("root", path: "/"), cookie("near", path: "/ap")],
                                       institution: uni)
        #expect(root?.cookies["rt"] == "root", "/ap isn't a path prefix of /api/")
    }

    @Test("#33 a university whose first sync failed shows the failed state, not an empty term")
    func neptunNeverLoaded() {
        var s = Snapshot()
        s.university = true
        #expect(TermState.current(s, loading: false) == .failed)
        #expect(TermState.current(s, loading: true) == .loading)
        s.updated = Date()
        #expect(TermState.current(s, loading: false) == .courses([]))
        s.courseListUnavailable = true
        #expect(TermState.current(s, loading: false) == .failed)
    }

    @Test("#16 a list that has never loaded isn't an empty one")
    func neverLoadedLists() {
        var s = Snapshot()
        #expect(ListState.status("absences", data: s, loading: false, syncFailed: false) == .failed)
        #expect(ListState.status("absences", data: s, loading: true, syncFailed: false) == .loading)
        s.updated = Date()
        #expect(ListState.status("absences", data: s, loading: false, syncFailed: false) == .loaded)
        s.failed = ["absences"]
        #expect(ListState.status("absences", data: s, loading: false, syncFailed: false) == .failed)
    }

    @Test("#34 the Neptun login page says when it can't load")
    func neptunPageFails() {
        var failed: Error?
        let c = NeptunLoginWebView.Coordinator(institution: Institution(name: "T", web: URL(string: "https://uni.neptun.test/")!,
                                                                        api: URL(string: "https://uni.neptun.test/api/")!),
                                               onSession: { _ in }, onFailed: { failed = $0 })
        let web = WKWebView()
        c.webView(web, didFailProvisionalNavigation: nil, withError: URLError(.notConnectedToInternet))
        #expect((failed as? URLError)?.code == .notConnectedToInternet)
        failed = nil
        c.webView(web, didFail: nil, withError: NSError(domain: NSURLErrorDomain, code: NSURLErrorCancelled))
        #expect(failed == nil, "a navigation cancelled on purpose isn't a failure")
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

@Suite("Audit: timetable navigation")
struct AuditTimetableNavTests {
    let monday = budapest(2026, 12, 7)

    @Test("#35 back into an unloaded week lands on its last school day once it loads, a working Saturday too")
    func backOntoWorkingSaturday() {
        let (week, day) = TimetableNav.step(day: monday, week: monday, lessonDays: [], by: -1)
        #expect(day == monday.adding(days: -3), "Friday while unknown")
        let saturday = monday.adding(days: -2)
        #expect(TimetableNav.landing(asked: (week, day), week: week, day: day, lessonDays: [saturday]) == saturday)
        #expect(TimetableNav.landing(asked: (week, day), week: week, day: monday.adding(days: -5), lessonDays: [saturday]) == monday.adding(days: -5),
                "a day picked meanwhile stays")
        #expect(TimetableNav.landing(asked: nil, week: week, day: day, lessonDays: [saturday]) == day)
    }

    @Test("#36 a linked free weekend day is in the strip")
    func linkedWeekendDay() {
        let saturday = budapest(2026, 12, 19)
        #expect(TimetableNav.days(week: saturday.startOfWeek, lessonDays: [], keep: saturday).contains(saturday))
        #expect(!TimetableNav.days(week: saturday.startOfWeek, lessonDays: [], keep: nil).contains(saturday))
    }

    @Test("#37 with every week known and empty, it stays on today with no 'next school day' note")
    func emptyHolidayWeeks() {
        let now = monday.addingTimeInterval(9 * 3600)
        let day = TimetableNav.entryDay(now: now, lessons: [], synced: [monday, monday.adding(days: 7)])
        #expect(day == monday)
        #expect(TimetableNav.entryNote(now: now, shown: day, lessons: []) == nil)
        // the next week unknown: Friday evening still moves on to Monday
        let friday = monday.adding(days: 4)
        let l = lesson("x", day: friday, from: 480)
        #expect(TimetableNav.entryDay(now: friday.addingTimeInterval(20 * 3600), lessons: [l], synced: [monday]) == monday.adding(days: 7))
    }
}

@Suite("Audit: overlapping syncs")
struct AuditSnapshotTests {
    @Test("#13 a list that failed takes the newer saved sync's copy, not the one from when the download started")
    func failedPartFromNewerSave() throws {
        let start = Date().addingTimeInterval(-600)
        var base = Snapshot()
        base.updated = start
        base.absences = try absences(#"[{"Uid":"A1","Tantargy":\#(subjectJSON),"Datum":"2025-11-09T23:00:00Z","IgazolasAllapota":"Igazolt"}]"#)
        var saved = base
        saved.updated = start.addingTimeInterval(60)
        saved.absences = try absences(#"[{"Uid":"A2","Tantargy":\#(subjectJSON),"Datum":"2025-11-10T23:00:00Z","IgazolasAllapota":"Igazolt"}]"#)
        var new = base
        new.updated = Date()
        new.failed = ["absences"]
        new.keepLocalState(previous: base, saved: saved, base: base)
        #expect(new.absences.map(\.id) == ["A2"])
        var older = base
        older.updated = start.addingTimeInterval(-60)
        older.absences = []
        var again = base
        again.failed = ["absences"]
        again.keepLocalState(previous: base, saved: older, base: base)
        #expect(again.absences.map(\.id) == ["A1"], "an older file than the download's start isn't newer data")
    }

    @Test("a week kept into the file while a background sync downloaded stays; one only an older file has isn't downloaded")
    func weekKeptMeanwhile() {
        let monday = Date().startOfWeek, next = monday.adding(days: 7)
        var base = Snapshot()
        base.generation = 2
        base.updated = Date()
        base.syncedWeeks = [monday]
        var saved = base
        saved.lessons = [lesson("n1", day: next, from: 480)]
        saved.syncedWeeks = [monday, next]
        var new = base
        new.keepLocalState(previous: base, saved: saved, base: base)
        #expect(new.lessons.map(\.id) == ["n1"] && new.syncedWeeks == [monday, next])
        saved.generation = 1
        var again = base
        again.keepLocalState(previous: base, saved: saved, base: base)
        #expect(again.lessons.isEmpty && again.syncedWeeks == [monday])
    }
}

// MARK: - App state against the fake KRÉTA (keychain, cache, UserDefaults)

/// A school system whose answers a test sets one by one.
final class AuditProvider: SchoolProvider, @unchecked Sendable {
    var snapshot: Snapshot?
    var weeks: [Date: [Lesson]] = [:]
    var bodyError: Error?
    var file: Result<Data, Error> = .success(Data("%PDF-1.4".utf8))
    func fetch(old: Snapshot?) async throws -> Snapshot {
        guard let snapshot else { throw URLError(.notConnectedToInternet) }
        return snapshot
    }
    func week(_ start: Date) async throws -> [Lesson] { weeks[start] ?? [] }
    func fullMessage(_ id: String) async throws -> String? { if let bodyError { throw bodyError }; return "x" }
    func download(_ a: Firka.Attachment) async throws -> Data { try file.get() }
}

extension Global {
    @MainActor @Suite("Audit: app state", .serialized)
    final class AuditAppState {
        private let keys = [Pref.demo, Pref.seenGrades, Pref.surpriseGrades, Pref.liveActivity, Pref.lastBackgroundRun, Pref.account,
                            Pref.serverPush, Pref.serverAccount, Pref.serverTakeover, Pref.serverTakeoverBasis,
                            Pref.serverTakeoverVersion, Pref.serverTakeoverPrefs]
        nonisolated(unsafe) private let savedPrefs: [String: Any]
        private let savedToken = Token.load()
        private let savedNeptun = NeptunSession.load()
        private let savedCache = try? Data(contentsOf: Snapshot.file)
        let monday = Date().startOfWeek

        init() {
            savedPrefs = Dictionary(uniqueKeysWithValues: keys.compactMap { k in UserDefaults.standard.object(forKey: k).map { (k, $0) } })
            keys.forEach { UserDefaults.standard.removeObject(forKey: $0) }
            UserDefaults.standard.set(false, forKey: Pref.liveActivity)
            Token.delete()
            NeptunSession.delete()
            Snapshot.delete()
        }

        deinit {
            Stub.stop()
            TestFault.keychainDeletes = false
            keys.forEach { UserDefaults.standard.removeObject(forKey: $0) }
            for (k, v) in savedPrefs { UserDefaults.standard.set(v, forKey: k) }
            Token.delete()
            NeptunSession.delete()
            savedToken?.save()
            savedNeptun?.save()
            Snapshot.delete()
            try? savedCache?.write(to: Snapshot.file)
        }

        func store(cache: Snapshot? = nil, _ fake: FakeKreta = FakeKreta()) -> AppStore {
            testToken().save()
            cache?.save(widget: false)
            Stub.start(fake.reply)
            return AppStore()
        }

        @Test("#1 another account's login (reauthentication included) starts the screens over")
        func accountSwitchResetsScreens() async {
            let s = store()
            await s.refresh()
            let before = s.accountGeneration
            await s.signedIn(testToken(access: "acc1b"))
            #expect(s.accountGeneration == before, "the same account: the screens stay")
            await s.signedIn(testToken(access: "accB", user: "masik"))
            #expect(s.accountGeneration != before, "another account: no screen of the previous one stays mounted")
        }

        @Test("#2 a timetable week with a malformed row isn't a downloaded week")
        func malformedWeek() async throws {
            let monday = budapest(2026, 12, 7)
            let f = ISO8601DateFormatter()
            let sunday = lessonJSON("sun", start: monday.adding(days: -1).addingTimeInterval(8 * 3600))
            let broken = #"{"Uid":"a","Datum":null,"KezdetIdopont":"\#(f.string(from: monday.addingTimeInterval(8 * 3600)))","VegIdopont":"\#(f.string(from: monday.addingTimeInterval(9 * 3600)))","Tipus":{"Nev":"TanitasiOra"}}"#
            var fake = FakeKreta()
            fake.lessons = [sunday, broken]
            Stub.start(fake.reply)
            await #expect(throws: KretaError.badAnswer) { _ = try await KretaClient(token: testToken()).week(monday) }
        }

        @Test("#3 two clients holding different generations of one login renew it once")
        func concurrentRenewal() async throws {
            testToken(access: "acc2", refresh: "R2", expiresIn: -10).save()
            let gate = Gate()
            Stub.start { r in
                FakeKreta.name(r) == "token" ? .init(body: grantJSON(access: "acc3", refresh: "R3", idToken: jwt()), until: { gate.isOpen })
                    : .init(body: "[]")
            }
            let a = Task { try await TokenRefresher.shared.fresh(testToken(access: "acc1", refresh: "R1", expiresIn: -10), force: false) }
            let b = Task { try await TokenRefresher.shared.fresh(testToken(access: "acc2", refresh: "R2", expiresIn: -10), force: false) }
            try await Stub.waitForRequest { FakeKreta.name($0) == "token" }
            try await Task.sleep(for: .milliseconds(200))
            gate.release()
            let (ra, rb) = (try await a.value, try await b.value)
            #expect(Stub.requests.filter { FakeKreta.name($0) == "token" }.map { $0.form["refresh_token"] } == ["R2"])
            #expect(ra.refreshToken == "R3" && rb.refreshToken == "R3")
        }

        @Test("#4 a token answer without identity or refresh token is refused, the saved login stays")
        func incompleteGrant() async throws {
            testToken(access: "keep", refresh: "keepR").save()
            for body in [#"{"access_token":"fake","expires_in":3600}"#,
                         grantJSON(access: "fake", refresh: nil, idToken: jwt()),
                         grantJSON(access: "fake", refresh: "r", idToken: "not.a.jwt")] {
                Stub.start { _ in .init(body: body) }
                await #expect(throws: KretaError.badAnswer) { _ = try await Kreta.exchange(code: "c", verifier: "v") }
            }
            #expect(Token.load()?.accessToken == "keep")
        }

        @Test("#5 a logout whose keychain delete fails says so and stays logged in")
        func logoutKeychainFailure() async {
            let s = store()
            TestFault.keychainDeletes = true
            #expect(!s.logout())
            #expect(s.loggedIn && s.error != nil && Token.load() != nil)
            TestFault.keychainDeletes = false
            #expect(s.logout() && !s.loggedIn && Token.load() == nil)
        }

        @Test("#6 the login screen closing doesn't cancel the first sync")
        func loginNotCancelled() async throws {
            Token.delete()
            let gate = Gate()
            var fake = FakeKreta()
            fake.fail = []
            Stub.start { r in
                var reply = fake.reply(r)
                if FakeKreta.name(r) == "TanuloAdatlap" { reply.until = { gate.isOpen } }
                return reply
            }
            let s = AppStore()
            let login = Task { await s.signedIn(testToken()) }
            try await Stub.waitForRequest { FakeKreta.name($0) == "TanuloAdatlap" }
            #expect(s.loggedIn)
            login.cancel()  // the sheet's onDisappear
            gate.release()
            _ = await login.value
            for _ in 0..<100 where s.data.updated == nil { try await Task.sleep(for: .milliseconds(20)) }
            #expect(s.data.studentName == "Nagy László")
        }

        @Test("#7 after a failed sync, cached weeks older than its 5 minutes aren't written to the calendar")
        func staleWeeksNotExported() async {
            var cached = Snapshot()
            cached.studentName = "Nagy László"
            cached.lessons = [lesson("a", day: monday.adding(days: 1), from: 480)]
            cached.syncedWeeks = [monday]
            cached.updated = Date().addingTimeInterval(-3600)
            testToken().save()
            cached.save(widget: false)
            UserDefaults.standard.set("audit", forKey: Pref.account)
            let s = AppStore()
            let provider = AuditProvider()
            s.provider = provider
            let cal = FakeCalendars()
            let defaults = UserDefaults(suiteName: "audit-\(UUID())")!
            let out = await CalendarExport(backend: cal, defaults: defaults).refresh(store: s, starts: [monday], hidden: { _ in false })
            #expect(out?.skipped == [monday] && out?.changed == 0, "\(String(describing: out))")
        }

        @Test("#13 a sync that lands after a newer saved one keeps that one's copy of a list it failed to download")
        func overlappingRefresh() async throws {
            var a1 = Snapshot()
            a1.studentName = "Nagy László"
            a1.updated = Date().addingTimeInterval(-3600)
            a1.absences = try absences(#"[{"Uid":"A1","Tantargy":\#(subjectJSON),"Datum":"2025-11-09T23:00:00Z","IgazolasAllapota":"Igazolt"}]"#)
            let s = store(cache: a1)
            let provider = FakeProvider()
            provider.gate = Gate()
            var fallback = s.data
            fallback.updated = Date()
            fallback.failed = ["absences"]
            provider.snapshot = fallback
            s.provider = provider
            let background = SyncOrder.begin()  // the background task started first
            let run = Task { await s.refresh() }
            await provider.reached.wait()
            var a2 = s.data
            a2.updated = Date().addingTimeInterval(-60)
            a2.absences = try absences(#"[{"Uid":"A2","Tantargy":\#(subjectJSON),"Datum":"2025-11-10T23:00:00Z","IgazolasAllapota":"Igazolt"}]"#)
            a2.save(widget: false)
            SyncOrder.commit(background)
            provider.gate?.release()
            await run.value
            #expect(s.data.absences.map(\.id) == ["A2"] && Snapshot.load()?.absences.map(\.id) == ["A2"])
        }

        @Test("#14 an expired login on a message, attachment or other term asks to log in again")
        func detailReauth() async throws {
            let s = store()
            await s.refresh()
            let provider = AuditProvider()
            provider.bodyError = KretaError.reauth
            provider.file = .failure(KretaError.reauth)
            s.provider = provider
            await #expect(throws: KretaError.reauth) { _ = try await s.fullMessage("p99") }
            #expect(s.needsReauth)
            s.needsReauth = false
            await #expect(throws: KretaError.reauth) { _ = try await s.download(Firka.Attachment(id: "x9", name: "a.pdf", url: URL(string: "https://x.e-kreta.hu/a")!)) }
            #expect(s.needsReauth)
        }

        @Test("#14 an expired Neptun login on another term asks to log in again")
        func termReauth() async throws {
            let uni = Institution(name: "Teszt", web: URL(string: "https://uni.neptun.test/hallgatoi/")!, api: URL(string: "https://uni.neptun.test/hallgatoi/api/")!)
            let session = NeptunSession(loginID: UUID(), institution: uni, accessToken: neptunJWT("a", expires: Date().addingTimeInterval(-60)), cookies: [:])
            session.save()
            Stub.start { _ in .init(status: 401, body: "") }
            let s = AppStore()
            #expect(await s.courses(semester: Semester(id: "t1", name: "2025/26/2", current: false), refresh: true) == nil)
            #expect(s.needsReauth)
        }

        @Test("#15 a renewal sends the newest saved cookies, not the client's older ones")
        func neptunRenewalCookies() async throws {
            let uni = Institution(name: "Teszt", web: URL(string: "https://uni.neptun.test/hallgatoi/")!, api: URL(string: "https://uni.neptun.test/hallgatoi/api/")!)
            let access = neptunJWT("a", expires: Date().addingTimeInterval(10))
            let id = UUID()
            let persisted = Box(NeptunSession(loginID: id, institution: uni, accessToken: access, cookies: ["rt": "new"]))
            let store = NeptunClient.Store(load: { persisted.value }, save: { persisted.value = $0; return true })
            let fresh = neptunJWT("b", expires: Date().addingTimeInterval(600))
            Stub.start { r in
                r.url!.path.hasSuffix("GetNewTokens") ? .init(body: #"{"accessToken":"\#(fresh)"}"#) : .init(body: #"{"data":[]}"#)
            }
            let c = NeptunClient(session: NeptunSession(loginID: id, institution: uni, accessToken: access, cookies: ["rt": "old"]), store: store)
            let _: [NeptunTerm] = try await c.get("TakenSubjects/Terms")
            let renewal = try #require(Stub.requests.first { $0.url!.path.hasSuffix("GetNewTokens") })
            #expect(renewal.value(forHTTPHeaderField: "cookie") == "rt=new")
        }

        @Test("#20 a week downloaded again updates Home, the widget and the offline cache")
        func retriedWeekIsSaved() async throws {
            var cached = Snapshot()
            cached.studentName = "Nagy László"
            var l = lesson("a", day: monday.adding(days: 1), from: 480)
            l.room = "101"
            cached.lessons = [l]
            cached.syncedWeeks = [monday.adding(days: 7)]
            cached.updated = Date()
            let s = store(cache: cached)
            let provider = AuditProvider()
            l.room = "202"
            provider.weeks[monday] = [l]
            s.provider = provider
            _ = await s.lessons(week: monday)
            #expect(s.data.lessons.first?.room == "202" && s.data.syncedWeeks.contains(monday))
            #expect(Snapshot.load()?.lessons.first?.room == "202")
            let widget = WidgetData.decode(try Data(contentsOf: Shared.widgetFile))
            #expect(widget.lessons.first?.room == "202")
        }

        @Test("a week opened while a sync fails to download it stays, in the app and the offline cache")
        func weekOpenedDuringSync() async {
            let next = monday.adding(days: 7)
            var cached = Snapshot()
            cached.studentName = "Nagy László"
            cached.syncedWeeks = [monday]
            cached.updated = Date()
            let s = store(cache: cached)
            var fake = FakeKreta()
            fake.lessons = [lessonJSON("n1", start: next.addingTimeInterval(8 * 3600))]
            var failing = fake
            failing.failWeeks = [next]
            let asked = Counter(), held = Gate(), gate = Gate()
            Stub.start { [fake, failing] r in
                var failed = failing.reply(r)
                guard failed.status == 500, asked.next() == 0 else { return fake.reply(r) }  // only the sync's own request fails
                failed.until = { gate.isOpen }
                held.release()
                return failed
            }
            let run = Task { await s.refresh() }
            await held.wait()
            #expect(held.isOpen)
            #expect(await s.lessons(week: next).map(\.id) == ["n1"])
            #expect(s.data.syncedWeeks.contains(next))
            gate.release()
            await run.value
            #expect(s.error == nil && s.data.grades.count == 2, "the sync itself went through")
            #expect(s.data.lessons.map(\.id) == ["n1"] && s.data.syncedWeeks == [monday, next])
            let disk = Snapshot.load()
            #expect(disk?.lessons.map(\.id) == ["n1"] && disk?.syncedWeeks == [monday, next])
        }

        @Test("#25 a teacher message whose body comes back null isn't cached as empty")
        func nullBody() async throws {
            var fake = FakeKreta()
            fake.inbox = [inboxJSON(1)]
            let s = store(cache: nil, fake)
            await s.refresh()
            Stub.start { r in
                FakeKreta.name(r) == "uzenet" ? .init(body: #"{"azonosito":1,"tipus":{"kod":"BEERKEZETT"},"uzenet":{"azonosito":1,"kuldesDatum":"2026-11-18T09:50:50","szoveg":null}}"#)
                    : fake.reply(r)
            }
            await #expect(throws: KretaError.badAnswer) { _ = try await s.fullMessage("p1") }
            #expect(s.data.messageBodies?["p1"] == nil)
            Stub.start(fake.reply)
            #expect(try await s.fullMessage("p1") == "Teljes szöveg")
        }

        @Test("#26 an empty or HTML answer for a file isn't cached as the file")
        func badAttachment() async throws {
            let s = store()
            let provider = AuditProvider()
            s.provider = provider
            let a = Firka.Attachment(id: "audit-\(UUID())", name: "dolgozat.pdf", url: URL(string: "https://x.e-kreta.hu/a")!)
            for bad in [Data(), Data("  <!DOCTYPE html><html><body>Hiba</body></html>".utf8)] {
                provider.file = .success(bad)
                await #expect(throws: KretaError.badAnswer) { _ = try await s.download(a) }
            }
            provider.file = .success(Data("%PDF-1.4 ok".utf8))
            let url = try await s.download(a)
            #expect(try Data(contentsOf: url) == Data("%PDF-1.4 ok".utf8))
        }

        @Test("#28 a revealed grade corrected or deleted later doesn't stay as it was")
        func revealedGradeFollowsTheData() async throws {
            let s = store()
            UserDefaults.standard.set(true, forKey: Pref.surpriseGrades)
            s.surpriseGrades = true
            await s.refresh()
            var fake = FakeKreta()
            fake.grades.append(gradeJSON("g3", 2, 100, date: "2026-11-20T08:00:00Z"))
            Stub.start(fake.reply)
            await s.refresh()
            s.reveal(try #require(s.hiddenGrades.first { $0.id == "g3" }))
            #expect(s.newGradeRows.first { $0.id == "g3" }?.number == 2 && s.revealNotes["g3"] != nil)
            fake.grades[2] = gradeJSON("g3", 5, 100, date: "2026-11-20T08:00:00Z")
            Stub.start(fake.reply)
            await s.refresh()
            #expect(s.newGradeRows.first { $0.id == "g3" }?.number == 5, "corrected")
            #expect(s.revealNotes["g3"] == nil, "the old note no longer fits")
            fake.grades.removeLast()
            Stub.start(fake.reply)
            await s.refresh()
            #expect(!s.newGradeRows.contains { $0.id == "g3" }, "deleted")
        }

        @Test("#30 a pending server takeover is forgotten with the account")
        func takeoverForgotten() async {
            let s = store()
            UserDefaults.standard.set(true, forKey: Pref.serverTakeover)
            UserDefaults.standard.set(3, forKey: Pref.serverTakeoverBasis)
            UserDefaults.standard.set(4, forKey: Pref.serverTakeoverVersion)
            UserDefaults.standard.set(Data("{}".utf8), forKey: Pref.serverTakeoverPrefs)
            await s.signedIn(testToken(access: "accB", user: "masik"))
            for k in [Pref.serverTakeoverBasis, Pref.serverTakeoverVersion, Pref.serverTakeoverPrefs] {
                #expect(UserDefaults.standard.object(forKey: k) == nil, "\(k)")
            }
            #expect(!UserDefaults.standard.bool(forKey: Pref.serverTakeover))
        }

        @Test("#32 refreshing another term keeps its earlier result when a detail fails")
        func otherTermKeepsResult() async throws {
            let uni = Institution(name: "Teszt", web: URL(string: "https://uni.neptun.test/hallgatoi/")!, api: URL(string: "https://uni.neptun.test/hallgatoi/api/")!)
            NeptunSession(loginID: UUID(), institution: uni, accessToken: neptunJWT("a", expires: Date().addingTimeInterval(600)), cookies: [:]).save()
            var fake = FakeNeptun()
            fake.results = ["s1": #"{"resultValue":5,"resultName":"Jeles","passed":true}"#]
            Stub.start(fake.reply)
            let s = AppStore()
            let t1 = Semester(id: "t1", name: "2025/26/2", current: false)
            #expect(await s.courses(semester: t1)?.first { $0.subject.id == "s1" }?.number == 5)
            Stub.start { r in r.url!.path.hasSuffix("GetSubjectDetails") ? .init(status: 503, body: "") : fake.reply(r) }
            #expect(await s.courses(semester: t1, refresh: true)?.first { $0.subject.id == "s1" }?.number == 5)
        }
    }
}

// MARK: - Second-pass audit (#40–#54)

@Suite("Audit 2: pure logic")
@MainActor struct Audit2LogicTests {
    let monday = budapest(2026, 12, 7)

    @Test("#45 a cached absence with huge lateness is cleaned when read; sums can't trap for any input")
    func cachedLateness() throws {
        func absence(_ id: String) -> Absence {
            Absence(id: id, subject: Subject(id: "m", raw: "matek"), date: monday, late: true, lateMinutes: 5_000_000_000_000_000_000, state: .excused)
        }
        var s = Snapshot()
        s.studentName = "Nagy László"
        s.absences = [absence("1"), absence("2")]
        let e = JSONEncoder(), d = JSONDecoder()
        e.dateEncodingStrategy = .iso8601
        d.dateDecodingStrategy = .iso8601
        let back = try d.decode(Snapshot.self, from: e.encode(s))
        #expect(back.absences.allSatisfy { $0.late && $0.lateMinutes == nil }, "an impossible value isn't kept from an old cache")
        #expect(AbsenceStats(s.absences).lateMinutes >= 0, "models made directly: still no trap")
        #expect(AbsenceFilter.bySubject(s.absences).allSatisfy { $0.lateMinutes >= 0 })
        var ok = absence("3")
        ok.lateMinutes = 12
        #expect(AbsenceStats([ok]).lateMinutes == 12)
    }

    @Test("#46 #47 failed message sources, class averages and Neptun courses take a newer sync's copy, even in the same second")
    func refillEverythingThatFailed() throws {
        let t = Date(timeIntervalSince1970: 1_797_156_126.221)
        var base = Snapshot()
        base.generation = 1
        base.updated = t
        base.messageList = try inbox("[\(inboxJSON(1))]")
        base.messageSources = ["p"]
        base.classAverages = ["1,MAT": 3.5]
        base.courses = [Grade(id: "t2/s1", date: t, recorded: t, subject: Subject(id: "s1", raw: "Analízis"), kind: .other, value: .grade, number: nil)]
        var saved = base
        saved.generation = 2
        saved.updated = Date(timeIntervalSince1970: 1_797_156_126)  // the same second, as the file keeps it
        saved.messageList = try inbox("[\(inboxJSON(1)),\(inboxJSON(2))]")
        saved.classAverages = ["1,MAT": 3.9]
        saved.courses[0].number = 5
        saved.grades = saved.courses
        var new = base
        new.updated = Date(timeIntervalSince1970: 1_797_156_126.9)
        new.failed = ["messages.p", "classAverages", "courses"]
        new.keepLocalState(previous: base, saved: saved, base: base)
        #expect(Set(new.messageList.map(\.id)) == ["p1", "p2"])
        #expect(new.classAverages == ["1,MAT": 3.9])
        #expect(new.courses.first?.number == 5 && new.grades.first?.number == 5)
        #expect(new.failed.isEmpty, "the newer copy downloaded them")
        #expect(new.generation == 3)
        // an older file (a save that failed since) is not newer data, whatever its time says
        var older = saved
        older.generation = 0
        older.updated = t.addingTimeInterval(60)
        var again = base
        again.failed = ["messages.p"]
        again.keepLocalState(previous: base, saved: older, base: base)
        #expect(again.messageList.map(\.id) == ["p1"])
    }

    @Test("#49 HTML behind comments, a BOM or other markup isn't the file; real files and HTML/text attachments are")
    func attachmentContent() {
        let html = ["<!-- proxy --><html><body>Oops</body></html>", "\u{FEFF}<!DOCTYPE html><html></html>",
                    "<?xml version=\"1.0\"?><!DOCTYPE html><html></html>", "  <HEAD><title>Error</title></HEAD>",
                    "<body>Session expired</body>", "{\"error\":\"not found\"}"]
        for h in html { #expect(!Attachment.isFile(Data(h.utf8), name: "file.pdf"), "\(h)") }
        #expect(!Attachment.isFile(Data("<!-- x --><html></html>".utf8), name: "notes.txt"))
        #expect(!Attachment.isFile(Data("hello".utf8), name: "notes.txt", type: "text/html; charset=utf-8"), "an HTML answer for a text file")
        #expect(Attachment.isFile(Data("%PDF-1.7\n...".utf8), name: "file.pdf"))
        #expect(Attachment.isFile(Data([0x50, 0x4B, 0x03, 0x04, 0, 0]), name: "beadando.docx"))
        #expect(Attachment.isFile(Data([0xFF, 0xD8, 0xFF, 0xE0]), name: "kep.JPG"))
        #expect(Attachment.isFile(Data("<html><body>Feladat</body></html>".utf8), name: "feladat.html", type: "text/html"))
        #expect(Attachment.isFile(Data("Házi feladat: 12. oldal".utf8), name: "notes.txt", type: "text/plain"))
        #expect(Attachment.isFile(Data([1, 2, 3]), name: "ismeretlen.xyz"), "an unknown kind is trusted unless it looks like HTML")
    }

    @Test("#51 an explicitly negative weight isn't a fallback average; weightless and 0% grades still are")
    func negativeWeightFallback() {
        func g(_ id: String, _ n: Int, _ w: Int?, day: Int) -> Grade {
            let d = budapest(2026, 10, day)
            return Grade(id: id, date: d, recorded: d, subject: Subject(id: "m", raw: "matek"), kind: .midYear, value: .grade, number: n, weight: w)
        }
        #expect([g("a", 2, -50, day: 1)].average == nil)
        #expect([g("a", 2, -50, day: 1)].overallRunning.isEmpty)
        #expect([g("a", 4, nil, day: 1), g("b", 2, -50, day: 2)].average == 4, "the latest valid one")
        #expect([g("a", 3, nil, day: 1)].average == 3, "a weightless (half-year) grade is the fallback, as before")
        #expect([g("a", 3, 0, day: 1)].average == 3, "a 0% grade alone too")
        #expect([g("a", 4, nil, day: 1), g("b", 2, -50, day: 2)].overallRunning.map(\.value) == [4, 4])
    }

    @Test("#52 a known-empty weekend stays on its day with no 'next teaching day'; an unknown next week still moves on")
    func emptyWeekend() {
        let saturday = budapest(2026, 12, 12), sunday = budapest(2026, 12, 13), next = budapest(2026, 12, 14)
        for day in [saturday, sunday] {
            let now = day.addingTimeInterval(10 * 3600)
            for synced in [Set([monday, next]), Set([monday, next, next.adding(days: 7)])] {  // one break week, two
                let shown = TimetableNav.entryDay(now: now, lessons: [], synced: synced)
                #expect(shown == day, "\(day) \(synced.count)")
                #expect(TimetableNav.openingDay(today: day, lessonDays: [], synced: synced) == day)
                #expect(TimetableNav.weekendNote(today: day, shown: shown, lessonDays: [], synced: synced) == nil)
                #expect(TimetableNav.entryNote(now: now, shown: shown, lessons: []) == nil)
            }
            #expect(TimetableNav.entryDay(now: now, lessons: [], synced: [monday]) == next, "next week unknown: Monday, as before")
            #expect(TimetableNav.openingDay(today: day, lessonDays: [], synced: [monday]) == next)
            #expect(TimetableNav.weekendNote(today: day, shown: next, lessonDays: [], synced: [monday]) != nil)
        }
    }

    @Test("#54 an empty, conflicting or ambiguous OAuth callback is refused; a valid one goes through")
    func strictRedirect() throws {
        let base = "https://mobil.e-kreta.hu/ellenorzo-student/prod/oauthredirect"
        for q in ["?state=s&code=", "?state=s&code=%20", "?state=s&code=c&error=access_denied", "?state=s&code=c&code=d",
                  "?state=s&state=s&code=c", "?state=s&state=x&code=c"] {
            guard case .failure? = Kreta.redirectOutcome(URL(string: base + q)!, state: "s") else { Issue.record("\(q) must fail"); continue }
        }
        #expect(try Kreta.redirectOutcome(URL(string: base + "?code=c1&state=s&session_state=xyz")!, state: "s")?.get() == "c1")
    }

    @Test("#9 the background refresh is scheduled on the main actor, wherever it's asked from")
    func scheduleOnMain() async {
        Background.lastScheduleOnMain = nil
        await Task.detached { await Background.schedule() }.value
        #expect(Background.lastScheduleOnMain == true)
    }
}

extension Global {
    @MainActor @Suite("Audit 2: app state", .serialized)
    final class Audit2AppState {
        private let keys = [Pref.demo, Pref.seenGrades, Pref.surpriseGrades, Pref.liveActivity, Pref.lastBackgroundRun, Pref.account]
        nonisolated(unsafe) private let savedPrefs: [String: Any]
        nonisolated(unsafe) private let installed: Any?
        private let savedToken = Token.load()
        private let savedNeptun = NeptunSession.load()
        private let savedCache = try? Data(contentsOf: Snapshot.file)
        let uni = Institution(name: "Teszt", web: URL(string: "https://uni.neptun.test/hallgatoi/")!, api: URL(string: "https://uni.neptun.test/hallgatoi/api/")!)

        init() {
            savedPrefs = Dictionary(uniqueKeysWithValues: keys.compactMap { k in UserDefaults.standard.object(forKey: k).map { (k, $0) } })
            installed = UserDefaults.standard.object(forKey: Pref.installed)
            keys.forEach { UserDefaults.standard.removeObject(forKey: $0) }
            UserDefaults.standard.set(true, forKey: Pref.installed)
            UserDefaults.standard.set(false, forKey: Pref.liveActivity)
            Token.delete()
            NeptunSession.delete()
            Snapshot.delete()
        }

        deinit {
            Stub.stop()
            TestFault.keychainDeletes = false
            TestFault.failingDeletes = []
            keys.forEach { UserDefaults.standard.removeObject(forKey: $0) }
            for (k, v) in savedPrefs { UserDefaults.standard.set(v, forKey: k) }
            UserDefaults.standard.set(installed, forKey: Pref.installed)
            Token.delete()
            NeptunSession.delete()
            savedToken?.save()
            savedNeptun?.save()
            Snapshot.delete()
            try? savedCache?.write(to: Snapshot.file)
        }

        func store(cache: Snapshot? = nil, _ fake: FakeKreta = FakeKreta()) -> AppStore {
            testToken().save()
            cache?.save(widget: false)
            Stub.start(fake.reply)
            UserDefaults.standard.set("audit", forKey: Pref.account)
            return AppStore()
        }

        func neptunSession() -> NeptunSession {
            NeptunSession(institution: uni, accessToken: neptunJWT("n", expires: Date().addingTimeInterval(600)), cookies: [:])
        }

        @Test("#40 a lesson of no length doesn't make its week known: the calendar keeps its event (end to end)")
        func zeroLengthLesson() async throws {
            let week = Date().startOfWeek.adding(days: 14)  // a week no sync downloads
            let start = week.adding(days: 1).addingTimeInterval(8 * 3600)
            var fake = FakeKreta()
            fake.lessons = [lessonJSON("a", start: start)]
            var cached = Snapshot()
            cached.studentName = "Nagy László"
            cached.updated = Date()
            let cal = FakeCalendars()
            let defaults = UserDefaults(suiteName: "audit2-\(UUID())")!
            let first = await CalendarExport(backend: cal, defaults: defaults).refresh(store: store(cache: cached, fake), starts: [week], hidden: { _ in false })
            #expect(first?.added == 1)
            let f = ISO8601DateFormatter()
            fake.lessons = [lessonJSON("a", start: start).replacingOccurrences(of: f.string(from: start.addingTimeInterval(2700)), with: f.string(from: start))]
            Stub.start(fake.reply)
            let out = await CalendarExport(backend: cal, defaults: defaults).refresh(store: AppStore(), starts: [week], hidden: { _ in false })
            #expect(out?.skipped == [week] && out?.removed == 0, "\(String(describing: out))")
            #expect(cal.events.values.flatMap { $0 }.map(\.title) == ["Matematika"], "the exported event stays")
            await #expect(throws: KretaError.badAnswer) { _ = try await KretaClient(token: testToken()).week(week) }
        }

        @Test("#40 school-calendar events of no length and the extra day asked for still pass")
        func legitimateRows() async throws {
            let week = budapest(2026, 12, 7)
            let f = ISO8601DateFormatter()
            let day = week.adding(days: 2)
            let event = #"{"Uid":"e1","Datum":"\#(f.string(from: day))","KezdetIdopont":"\#(f.string(from: day))","VegIdopont":"\#(f.string(from: day))","Nev":"Tanítás nélküli munkanap","Tipus":{"Nev":"TanevRendjeEsemeny"}}"#
            var fake = FakeKreta()
            fake.lessons = [lessonJSON("sun", start: week.adding(days: -1).addingTimeInterval(8 * 3600)), event, lessonJSON("l1", start: week.addingTimeInterval(8 * 3600))]
            Stub.start(fake.reply)
            let rows = try await KretaClient(token: testToken()).week(week)
            #expect(Set(rows.map(\.uid)) == ["e1", "l1"])
        }

        @Test("#41 a Neptun week with an unreadable, dateless or zero-length class isn't a loaded week",
              arguments: [#"{"classInstanceId":"a","title":"A","start":"%S","end":null}"#,
                          #"{"classInstanceId":"a","title":"A","start":123,"end":"%E"}"#,
                          #"{"classInstanceId":"a","title":"A"}"#,
                          #"{"classInstanceId":"a","title":"A","start":"%S","end":"%S"}"#,
                          #"{"title":"A","start":"%E","end":"%S"}"#])
        func neptunIncompleteWeek(row: String) async throws {
            let monday = Date().startOfWeek
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.timeZone = Calendar.hu.timeZone
            f.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
            let s = f.string(from: monday.addingTimeInterval(9 * 3600)), e = f.string(from: monday.addingTimeInterval(10 * 3600))
            var fake = FakeNeptun()
            let valid = #"{"classInstanceId":"b","title":"B","start":"\#(s)","end":"\#(e)"}"#
            fake.calendar = "[\(row.replacingOccurrences(of: "%S", with: s).replacingOccurrences(of: "%E", with: e)),\(valid)]"
            Stub.start(fake.reply)
            let p = NeptunProvider(session: neptunSession())
            await #expect(throws: KretaError.badAnswer) { _ = try await p.week(monday) }
            fake.calendar = "[\(valid),{\"title\":\"no times\"}]"
            Stub.start(fake.reply)
            #expect(try await p.week(monday).map(\.id) == ["b"], "a row that isn't a class (no id, no times) is still left out")
        }

        @Test("#42 a week retried right after an in-memory sync is saved, though the file keeps whole seconds")
        func retriedWeekAfterRealSync() async throws {
            let monday = Date().startOfWeek
            var fake = FakeKreta()
            fake.failWeeks = [monday]
            let s = store(cache: nil, fake)
            await s.refresh()
            #expect(!s.data.syncedWeeks.contains(monday))
            #expect(s.data.updated.map { $0.timeIntervalSince1970.rounded() != $0.timeIntervalSince1970 } == true, "a real sync's time")
            fake.failWeeks = []
            fake.lessons = [lessonJSON("r1", start: monday.addingTimeInterval(8 * 3600))]
            Stub.start(fake.reply)
            _ = await s.lessons(week: monday)
            let disk = try #require(Snapshot.load())
            #expect(disk.syncedWeeks.contains(monday) && disk.lessons.contains { $0.id == "r1" })
            #expect(WidgetData.decode(try Data(contentsOf: Shared.widgetFile)).syncedWeeks.contains(monday))
        }

        @Test("#43 KRÉTA → Neptun: the old login not removable means the switch fails and the old one stays in charge",
              arguments: [Set<String>(["kreta-token", "neptun"]), ["kreta-token"]])
        func kretaToNeptun(failing: Set<String>) async {
            let s = store()
            await s.refresh()
            TestFault.failingDeletes = failing
            #expect(await !s.signedIn(neptun: neptunSession()))
            #expect(s.provider is KretaProvider && s.error != nil)
            TestFault.failingDeletes = []
            #expect(AppStore().provider is KretaProvider, "the next launch: the account still shown")
            if !failing.contains("neptun") { #expect(NeptunSession.load() == nil, "the new login taken back") }
        }

        @Test("#43 Neptun → KRÉTA: the old login not removable means the switch fails and nothing new is kept")
        func neptunToKreta() async {
            Stub.start(FakeNeptun().reply)
            neptunSession().save()
            let s = AppStore()
            TestFault.failingDeletes = ["neptun"]
            #expect(await !s.signedIn(testToken(user: "uj")))
            #expect(Token.load() == nil && s.provider is NeptunProvider && s.error != nil)
            TestFault.failingDeletes = []
            #expect(AppStore().provider is NeptunProvider)
        }

        @Test("#43 Neptun → KRÉTA with no deletion working: the new login is what launches restore; the old one can't come back")
        func neptunToKretaNothingDeletes() async {
            Stub.start(FakeNeptun().reply)
            neptunSession().save()
            let s = AppStore()
            TestFault.failingDeletes = ["kreta-token", "neptun"]
            #expect(await s.signedIn(testToken(user: "uj")), "the new token can't be taken back: the switch stands")
            #expect(!s.logout() && s.loggedIn, "and no logout while the old login can't go: nothing old is restored later")
            TestFault.failingDeletes = []
            #expect((AppStore().provider as? KretaProvider) != nil, "the new KRÉTA account, never the previous Neptun one")
            #expect(s.logout() && Token.load() == nil && NeptunSession.load() == nil, "a working logout removes both")
        }

        @Test("#44 the reinstall clean-up counts as done only once the old logins are gone")
        func reinstallCleanup() {
            let d = UserDefaults(suiteName: "audit2-reinstall-\(UUID())")!
            testToken().save()
            TestFault.keychainDeletes = true
            AppStore.forgetLoginsAfterReinstall(d)
            #expect(d.object(forKey: Pref.installed) == nil, "not done: tried again next launch")
            TestFault.keychainDeletes = false
            AppStore.forgetLoginsAfterReinstall(d)
            #expect(Token.load() == nil && d.bool(forKey: Pref.installed))
        }

        @Test("#44 no automatic login while the reinstall clean-up is unresolved")
        func noLoginWhileCleanupPending() {
            testToken().save()
            UserDefaults.standard.removeObject(forKey: Pref.installed)
            TestFault.keychainDeletes = true
            let s = AppStore()
            TestFault.keychainDeletes = false
            #expect(!s.loggedIn && s.provider == nil)
        }

        @Test("#46 an inbox that failed keeps a newer saved sync's messages (overlapping syncs)")
        func overlappingInbox() async throws {
            var fake = FakeKreta()
            fake.inbox = [inboxJSON(1)]
            let s = store(cache: nil, fake)
            await s.refresh()
            let gate = Gate()
            fake.fail = ["postaladaelemek"]
            Stub.start { r in
                var reply = fake.reply(r)
                if FakeKreta.name(r) == "TanuloAdatlap" { reply.until = { gate.isOpen } }
                return reply
            }
            let background = SyncOrder.begin()  // started first, saves while the foreground one downloads
            let run = Task { await s.refresh() }
            try await Stub.waitForRequest { FakeKreta.name($0) == "TanuloAdatlap" }
            var newer = try #require(Snapshot.load())
            newer.messageList = try inbox("[\(inboxJSON(1)),\(inboxJSON(2))]")
            newer.generation += 1
            newer.updated = Date()
            newer.save(widget: false)
            SyncOrder.commit(background)
            gate.release()
            await run.value
            #expect(Set(s.data.messageList.map(\.id)) == ["p1", "p2"])
            #expect(s.data.failed.isEmpty)
        }

        @Test("#46 a sync marks the message sources and class averages it failed")
        func failedPartsMarked() async throws {
            var fake = FakeKreta()
            fake.fail = ["postaladaelemek", "OsztalyCsoportok"]
            Stub.start(fake.reply)
            let snap = try await Snapshot.fetch(KretaClient(token: testToken()), old: nil)
            #expect(snap.failed.isSuperset(of: ["messages.p", "classAverages"]) && !snap.failed.contains("messages.n"))
            var neptun = FakeNeptun()
            neptun.fail = ["TakenSubjects"]
            Stub.start(neptun.reply)
            #expect(try await NeptunProvider(session: neptunSession()).fetch(old: nil).failed.contains("courses"))
        }

        @Test("#47 a background sync saved in the same second as the foreground one still counts as newer")
        func sameSecondSyncs() async throws {
            var fake = FakeKreta()
            let s = store(cache: nil, fake)
            // early in a second, so the two syncs below share it
            while Date().timeIntervalSince1970.truncatingRemainder(dividingBy: 1) > 0.15 { try await Task.sleep(for: .milliseconds(5)) }
            await s.refresh()
            Stub.start { r in FakeKreta.name(r) == "HaziFeladatok" ? .init(body: "[\(homeworkRow)]") : fake.reply(r) }
            #expect(await Background.run(serverSends: { false }))
            fake.fail = ["HaziFeladatok"]
            Stub.start(fake.reply)
            await s.refresh()
            #expect(s.data.homework.map(\.id) == ["h1"], "the background sync's homework, not the empty list this one fell back on")
        }

        @Test("#48 empty → failed → a new one: announced (homework, tests, absences); a list's first ever load still isn't")
        func notificationHistory() async throws {
            let c = KretaClient(token: testToken())
            var fake = FakeKreta()
            func filled(_ r: URLRequest) -> Stub.Reply {
                switch FakeKreta.name(r) {
                case "HaziFeladatok": .init(body: "[\(homeworkRow)]")
                case "BejelentettSzamonkeresek": .init(body: "[\(testRow)]")
                case "Mulasztasok": .init(body: "[\(absenceRow)]")
                default: fake.reply(r)
                }
            }
            let kinds: Set<String> = ["homework", "tests", "absences"]
            func news(_ old: Snapshot, _ new: Snapshot) -> Set<String> {
                Set(Notifier.changes(old: old, new: new, now: Date(), enabled: { _ in true }, surprise: true, isHidden: { _ in false }).map(\.id))
                    .intersection(kinds)
            }
            Stub.start(fake.reply)
            let empty = try await Snapshot.fetch(c, old: nil)
            fake.fail = ["HaziFeladatok", "BejelentettSzamonkeresek", "Mulasztasok"]
            Stub.start(fake.reply)
            let outage = try await Snapshot.fetch(c, old: empty)
            Stub.start(filled)
            #expect(news(outage, try await Snapshot.fetch(c, old: outage)) == kinds, "verified empty before the outage")

            Stub.start(fake.reply)  // the endpoints never loaded
            let never = try await Snapshot.fetch(c, old: nil)
            Stub.start(filled)
            #expect(news(never, try await Snapshot.fetch(c, old: never)).isEmpty, "the first load is the baseline")
        }

        @Test("#49 an HTML answer by its Content-Type isn't cached as a text attachment")
        func attachmentMetadata() async throws {
            let s = store()
            Stub.start { _ in .init(body: "Hiba történt", headers: ["Content-Type": "text/html; charset=utf-8"]) }
            let a = Firka.Attachment(id: "audit2-\(UUID())", name: "jegyzet.txt", url: URL(string: "https://x.e-kreta.hu/f/1")!)
            await #expect(throws: KretaError.badAnswer) { _ = try await s.download(a) }
            Stub.start { _ in .init(body: "Házi feladat", headers: ["Content-Type": "text/plain"]) }
            #expect(try String(contentsOf: try await s.download(a), encoding: .utf8) == "Házi feladat")
        }

        @Test("#50 a file cached empty or as an HTML page by an earlier build is downloaded again")
        func poisonedCache() async throws {
            let s = store()
            let provider = AuditProvider()
            s.provider = provider
            for bad in [Data(), Data("<html><body>Hiba</body></html>".utf8)] {
                let a = Firka.Attachment(id: "audit2-\(UUID())", name: "dolgozat.pdf", url: URL(string: "https://x.e-kreta.hu/a")!)
                let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("attachments/\(a.id)")
                try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                try bad.write(to: dir.appendingPathComponent(a.safeFileName))
                provider.file = .success(Data("%PDF-1.4 jo".utf8))
                #expect(try Data(contentsOf: try await s.download(a)) == Data("%PDF-1.4 jo".utf8))
            }
        }
    }
}
