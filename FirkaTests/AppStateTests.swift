import Foundation
import Testing
@testable import Firka

extension Global {
    /// AppStore against the fake KRÉTA and Neptun: logins and what fails in them, overlapping and partly failed syncs, and
    /// what the store keeps of weeks, messages, files and grades.
    @MainActor @Suite("App state: logins, partial syncs, what is kept", .serialized)
    final class AppState {
        private let saved = SavedAppState()
        let monday = Date().startOfWeek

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

        @Test("a launch before the first unlock: locked, not logged out; the next store signs in")
        func startedLocked() {
            testToken().save()
            TestFault.keychainLocked = true
            defer { TestFault.keychainLocked = false }
            let locked = AppStore()
            #expect(locked.startedLocked && !locked.loggedIn)
            TestFault.keychainLocked = false
            let s = AppStore(afterLocked: true)
            #expect(!s.startedLocked && s.loggedIn && s.provider is KretaProvider)
        }

        @Test("...and with the settings still empty after the unlock it shows no one, but the login stays for the next launch")
        func settingsStillEmptyAfterUnlock() {
            testToken().save()
            [Pref.installed, Pref.account, Pref.seenGrades, Pref.lastBackgroundRun].forEach { UserDefaults.standard.removeObject(forKey: $0) }
            #expect(!AppStore(afterLocked: true).loggedIn)
            #expect(Token.load() != nil && UserDefaults.standard.object(forKey: Pref.installed) == nil)
        }

        @Test("no login saved: not locked")
        func notLockedWithoutLogin() {
            TestFault.keychainLocked = true
            defer { TestFault.keychainLocked = false }
            #expect(!AppStore().startedLocked)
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

        @Test("#43 Neptun → KRÉTA with no deletion working: the new login is what launches restore; the old one waits parked")
        func neptunToKretaNothingDeletes() async {
            Stub.start(FakeNeptun().reply)
            neptunSession().save()
            let s = AppStore()
            TestFault.failingDeletes = ["kreta-token", "neptun"]
            #expect(await s.signedIn(testToken(user: "uj")), "the new token can't be taken back: the switch stands")
            #expect(!s.logout() && s.provider is KretaProvider, "and no logout while the new login can't go")
            TestFault.failingDeletes = []
            #expect((AppStore().provider as? KretaProvider) != nil, "the new KRÉTA account, never the previous Neptun one")
            #expect(s.logout() && Token.load() == nil && s.provider is NeptunProvider, "a working logout brings the parked one back")
            #expect(s.logout() && !s.loggedIn && NeptunSession.load() == nil && Accounts.all()?.isEmpty == true)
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

        @Test("#44 no automatic login while the reinstall clean-up is unresolved")
        func noLoginWhileCleanupPending() {
            testToken().save()
            UserDefaults.standard.removeObject(forKey: Pref.installed)
            TestFault.keychainDeletes = true
            let s = AppStore()
            TestFault.keychainDeletes = false
            #expect(!s.loggedIn && s.provider == nil)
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
            await until(2) { s.data.updated != nil }
            #expect(s.data.studentName == "Nagy László")
        }

        @Test("#14 an expired login on a message, attachment or other term asks to log in again")
        func detailReauth() async throws {
            let s = store()
            await s.refresh()
            let provider = FakeProvider()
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
            neptunSession(expiresIn: -60, loginID: UUID()).save()
            Stub.start { _ in .init(status: 401, body: "") }
            let s = AppStore()
            #expect(await s.courses(semester: Semester(id: "t1", name: "2025/26/2", current: false), refresh: true) == nil)
            #expect(s.needsReauth)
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

        @Test("#13 a sync that lands after a newer saved one keeps that one's copy of a list it failed to download")
        func overlappingRefresh() async throws {
            var a1 = cachedSnapshot()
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
            func newKinds(_ old: Snapshot, _ new: Snapshot) -> Set<String> { Set(news(old, new).map(\.id)).intersection(kinds) }
            Stub.start(fake.reply)
            let empty = try await Snapshot.fetch(c, old: nil)
            fake.fail = ["HaziFeladatok", "BejelentettSzamonkeresek", "Mulasztasok"]
            Stub.start(fake.reply)
            let outage = try await Snapshot.fetch(c, old: empty)
            Stub.start(filled)
            #expect(newKinds(outage, try await Snapshot.fetch(c, old: outage)) == kinds, "verified empty before the outage")

            Stub.start(fake.reply)  // the endpoints never loaded
            let never = try await Snapshot.fetch(c, old: nil)
            Stub.start(filled)
            #expect(newKinds(never, try await Snapshot.fetch(c, old: never)).isEmpty, "the first load is the baseline")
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

        @Test("a tapped notification finds the item a background refresh saved while the app was suspended")
        func linkToBackgroundNews() async throws {
            var old = cachedSnapshot()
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

        @Test("#195 a week downloaded on its own failing is no failed sync; a sync failing is")
        func syncFailedOnly() async {
            let store = AppStore()
            let fake = FakeProvider(), far = Date().startOfWeek.adding(days: 70)
            fake.failWeeks = [far]
            store.provider = fake
            _ = await store.lessons(week: far)
            #expect(store.error != nil && !store.syncFailed)
            store.provider = ScriptedWeeks([])  // no snapshot: the sync fails as offline
            await store.refresh()
            #expect(store.syncFailed)
            // #257 it stays while the next sync runs, and that one's success clears it, whatever else it couldn't get
            let next = FakeProvider()
            next.snapshot.failed = ["tests", "homework", "absences", "classAverages", "messages.p"]
            next.gate = Gate()
            store.provider = next
            let sync = Task { await store.refresh() }
            await next.reached.wait()
            #expect(store.syncFailed && store.loading)
            next.gate?.release()
            await sync.value
            #expect(!store.syncFailed && store.data.failed.count == 5)
        }

        @Test("#20 a week downloaded again updates Home, the widget and the offline cache")
        func retriedWeekIsSaved() async throws {
            var cached = cachedSnapshot(age: 0)
            var l = lesson("a", day: monday.adding(days: 1), from: 480)
            l.room = "101"
            cached.lessons = [l]
            cached.syncedWeeks = [monday.adding(days: 7)]
            let s = store(cache: cached)
            let provider = FakeProvider()
            l.room = "202"
            provider.weeks[monday] = [l]
            s.provider = provider
            _ = await s.lessons(week: monday)
            #expect(s.data.lessons.first?.room == "202" && s.data.syncedWeeks.contains(monday))
            #expect(Snapshot.load()?.lessons.first?.room == "202")
            let widget = WidgetData.decode(try Data(contentsOf: Shared.widgetFile))
            #expect(widget.lessons.first?.room == "202")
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

        @Test("a week opened while a sync fails to download it stays, in the app and the offline cache")
        func weekOpenedDuringSync() async {
            let next = monday.adding(days: 7)
            var cached = cachedSnapshot(age: 0)
            cached.syncedWeeks = [monday]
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

        @Test("#7 after a failed sync, cached weeks older than its 5 minutes aren't written to the calendar")
        func staleWeeksNotExported() async {
            var cached = cachedSnapshot()
            cached.lessons = [lesson("a", day: monday.adding(days: 1), from: 480)]
            cached.syncedWeeks = [monday]
            testToken().save()
            cached.save(widget: false)
            UserDefaults.standard.set("audit", forKey: Pref.account)
            let s = AppStore()
            let provider = FakeProvider()
            provider.fetchError = URLError(.notConnectedToInternet)
            s.provider = provider
            let cal = FakeCalendars()
            let defaults = UserDefaults(suiteName: "audit-\(UUID())")!
            let out = await CalendarExport(backend: cal, defaults: defaults).refresh(store: s, starts: [monday], hidden: { _ in false })
            #expect(out?.skipped == [monday] && out?.changed == 0, "\(String(describing: out))")
        }

        @Test("#40 a lesson of no length doesn't make its week known: the calendar keeps its event (end to end)")
        func zeroLengthLesson() async throws {
            let week = Date().startOfWeek.adding(days: 14)  // a week no sync downloads
            let start = week.adding(days: 1).addingTimeInterval(8 * 3600)
            var fake = FakeKreta()
            fake.lessons = [lessonJSON("a", start: start)]
            UserDefaults.standard.set("audit", forKey: Pref.account)
            let cal = FakeCalendars()
            let defaults = UserDefaults(suiteName: "audit2-\(UUID())")!
            let first = await CalendarExport(backend: cal, defaults: defaults).refresh(store: store(cache: cachedSnapshot(age: 0), fake), starts: [week], hidden: { _ in false })
            #expect(first?.added == 1)
            let f = ISO8601DateFormatter()
            fake.lessons = [lessonJSON("a", start: start).replacingOccurrences(of: f.string(from: start.addingTimeInterval(2700)), with: f.string(from: start))]
            Stub.start(fake.reply)
            let out = await CalendarExport(backend: cal, defaults: defaults).refresh(store: AppStore(), starts: [week], hidden: { _ in false })
            #expect(out?.skipped == [week] && out?.removed == 0, "\(String(describing: out))")
            #expect(cal.events.values.flatMap { $0 }.map(\.title) == ["Matematika"], "the exported event stays")
            await #expect(throws: KretaError.badAnswer) { _ = try await KretaClient(token: testToken()).week(week) }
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
            let provider = FakeProvider()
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
            let provider = FakeProvider()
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

        @Test("#32 refreshing another term keeps its earlier result when a detail fails")
        func otherTermKeepsResult() async throws {
            neptunSession(loginID: UUID()).save()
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
