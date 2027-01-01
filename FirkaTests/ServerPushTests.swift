import Foundation
import Testing
@testable import Firka

/// Notifications from the owner's server (server/push): what the phone sends it, and that the phone stays quiet then.
@Suite("Server notifications")
struct ServerPushTests {
    @Test("the settings go in the shape server/push/poll.mjs reads")
    func prefsShape() throws {
        let l = lesson("l1", day: budapest(2026, 11, 26), from: 10 * 60, number: 3)
        let p = ServerPush.Prefs(kinds: ["notifyGrades": false], surprise: true, subjects: ["Irodalom": "Iroda"], teachers: [:],
                                 hidden: [HideRule(.weekly, for: l), HideRule(.subject, for: l)])
        let json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(p)) as? [String: Any])
        #expect(Set(json.keys) == ["kinds", "surprise", "subjects", "teachers", "hidden"])
        let rules = try #require(json["hidden"] as? [[String: AnyHashable]])
        #expect(try rules.at(0) == ["kind": "weekly", "subject": "Matematika", "weekday": 5, "slot": "3"])  // Thursday; 1 = Sunday
        #expect(try rules.at(1) == ["kind": "subject", "subject": "Matematika"])
    }

    @Test("the server is in charge only when confirmed")
    func inCharge() {
        let b = ServerPush.Prefs.Account(iss: "klik1", user: "B"), a = ServerPush.Prefs.Account(iss: "klik1", user: "A")
        #expect(ServerPush.isActive(configured: true, switchedOn: true, current: b, confirmed: b))
        #expect(!ServerPush.isActive(configured: true, switchedOn: true, current: b, confirmed: a), "it polls A: B's phone keeps its own")
        #expect(!ServerPush.isActive(configured: true, switchedOn: true, current: b, confirmed: nil), "not confirmed yet")
        #expect(!ServerPush.isActive(configured: true, switchedOn: true, current: nil, confirmed: nil), "a university account")
        #expect(!ServerPush.isActive(configured: false, switchedOn: true, current: b, confirmed: b), "a build without a server")
        #expect(!ServerPush.isActive(configured: true, switchedOn: false, current: b, confirmed: b))
    }

    @Test("status names the polled account")
    func statusAccount() throws {
        let st = try JSONDecoder().decode(ServerPush.Status.self, from: Data(#"{"loggedIn":true,"account":{"iss":"klik1","user":"A"}}"#.utf8))
        #expect(st.account == ServerPush.Prefs.Account(iss: "klik1", user: "A"))
        #expect(st.note(current: .init(iss: "klik1", user: "B")) != nil)
        #expect(st.note(current: .init(iss: "klik1", user: "A")) == nil)
    }

    @Test("Settings shows who sends notifications now")
    func deliveryMode() throws {
        let me = ServerPush.Prefs.Account(iss: "klik1", user: "A")
        func st(_ healthy: Bool, user: String = "A") throws -> ServerPush.Status {
            try JSONDecoder().decode(ServerPush.Status.self, from: Data(#"{"loggedIn":true,"healthy":\#(healthy),"account":{"iss":"klik1","user":"\#(user)"}}"#.utf8))
        }
        let denied = Notifier.blocker(auth: .denied, refresh: .available, lowPower: false)
        #expect(ServerPush.delivery(active: true, status: try st(true), current: me, blocker: denied)
                == .init(byServer: true, blocker: nil), "healthy: the server sends, the phone's permission doesn't matter")
        let down = ServerPush.delivery(active: true, status: try st(false), current: me, blocker: denied)
        #expect(down == .init(byServer: false, blocker: denied), "unhealthy: the phone sends, so its blocker is told")
        #expect(down.blocker == "A Firka értesítései ki vannak kapcsolva az iOS Beállításokban.")
        #expect(ServerPush.delivery(active: true, status: nil, current: me, blocker: nil).mode == "ez a telefon", "unreachable")
        #expect(ServerPush.delivery(active: true, status: try st(true, user: "B"), current: me, blocker: nil).mode == "ez a telefon", "another account")
        #expect(ServerPush.delivery(active: false, status: try st(true), current: me, blocker: nil).mode == "ez a telefon", "not confirmed")
    }

    @Test("#220 Settings says one thing about the server, and only when there is something to say")
    func serverNotice() throws {
        let me = ServerPush.Prefs.Account(iss: "klik1", user: "A")
        func st(_ state: String?, healthy: Bool = false, paused: Bool = false, user: String? = "A", known: Bool = true) throws -> Result<ServerPush.Status, Error> {
            var json: [String: Any] = ["loggedIn": user != nil, "healthy": healthy, "result": "Error: /data/state.json: EACCES", "lastOk": "2026-11-26T09:00:00.000Z"]
            if let user { json["account"] = ["iss": "klik1", "user": user] }
            if known { json["features"] = ["pause"]; json["paused"] = paused; json["state"] = state }
            return .success(try JSONDecoder().decode(ServerPush.Status.self, from: JSONSerialization.data(withJSONObject: json)))
        }
        func on(_ s: Result<ServerPush.Status, Error>?, conflict: Bool = false, unsent: Bool = false) -> String? {
            ServerPush.notice(s, current: me, conflict: conflict, unsent: unsent)?.text
        }
        #expect(try on(nil) == nil && on(st("ok", healthy: true)) == nil && on(st(nil, healthy: true, known: false)) == nil, "all well, or not read yet")
        let down: Result<ServerPush.Status, Error> = .failure(URLError(.cannotConnectToHost))
        var texts = [on(down), on(.failure(KretaError.http(403))), on(try st("ok", healthy: true), conflict: true), on(try st("ok", healthy: true, user: "B")),
                     on(try st("loggedOut", user: nil)), on(try st("paused", paused: true)), on(try st("ok", healthy: true), unsent: true)]
        for s in ["expired", "starting", "partial", "undelivered", "failed"] { texts.append(on(try st(s))) }
        #expect(texts.allSatisfy { $0 != nil } && Set(texts).count == texts.count, "each its own words: \(texts)")
        #expect(try on(st("stale")) == on(st("failed")) && on(st(nil, known: false)) == on(st("failed")), "an older server doesn't say which")
        #expect(!texts.contains { $0?.contains("EACCES") == true || $0?.contains("HTTP") == true || $0?.contains("/data") == true })

        func off(_ s: Result<ServerPush.Status, Error>?, conflict: Bool = false, pausing: Bool = false) -> ServerPush.Notice? {
            ServerPush.offNotice(s, current: me, conflict: conflict, pausing: pausing)
        }
        #expect(try off(st("paused", paused: true), pausing: true) == nil && off(down) == nil)
        // #230 a server signed out (an expired session ends there too), pausing or not, new or old; expiry only when it says so
        let signedOut = "A szerver nincs bejelentkezve a KRÉTÁ-ba. Jelentkeztesd be újra."
        for known in [true, false] { for pausing in [true, false] {
            let n = try off(st("loggedOut", user: nil, known: known), pausing: pausing)
            #expect(n == .init(text: signedOut), "\(known) \(pausing)")
        } }
        #expect(try off(st("expired"))?.text.contains("lejárt") == true && off(st("expired"))?.action == nil && off(st("expired"), pausing: true)?.action == .retry)
        let other = try off(st("ok", healthy: true, user: "B"), pausing: true)
        #expect(other != nil && other?.action == nil && other?.text.contains("B") == false, "another account: not ours to pause, not named")
        // nobody signed in here (the demo): the server's account isn't "another" one, and Settings has nothing to ask it
        #expect(try ServerPush.offNotice(st("ok", healthy: true, user: "B"), current: nil, conflict: false, pausing: false) == nil)
        #expect(!ServerPush.asksStatus(on: false, current: nil) && ServerPush.asksStatus(on: false, current: me) && ServerPush.asksStatus(on: true, current: nil))
        // #230 the standing warning goes only when the server says it's paused, and is true of each state
        func warning(_ s: Result<ServerPush.Status, Error>?) -> String { ServerPush.offWarning(s, current: me) ?? "" }
        let general = "A szerver továbbra is küldhet értesítéseket az ntfy appban a legutóbbi beállításokkal (meglepetésjegyek is)."
        #expect(try warning(st("paused", paused: true)).isEmpty)
        #expect(try [warning(nil), warning(down), warning(st("ok", healthy: true)), warning(st("partial")), warning(st("expired")),
                     warning(st("paused", paused: true, user: "B"))].allSatisfy { $0 == general })
        #expect(try warning(st(nil, healthy: true, known: false)).contains("csak ezt a telefont érinti") && !general.contains("csak ezt a telefont"))
        #expect(try warning(st("loggedOut", user: nil)).hasPrefix("A szerver most nem értesít"))
        #expect(try off(down, pausing: true)?.action == .retry && off(st("ok", healthy: true), pausing: true)?.action == .retry)
        #expect(try off(st("ok", healthy: true))?.action == .pause, "a reinstalled app can still switch it off there")
        #expect(try off(st("ok", healthy: true), conflict: true)?.action == nil && off(st("ok", healthy: true), conflict: true) != nil)
        #expect(try off(st(nil, healthy: true, known: false), pausing: true) == nil, "an older server: the standing warning says it")

        let paused = try st("paused", paused: true).get(), theirs = try st("paused", paused: true, user: "B").get(), old = try st(nil, healthy: true, known: false).get()
        #expect(paused.isPaused(me) && !theirs.isPaused(me) && !old.isPaused(me) && !old.canPause && paused.canPause)
        #expect(paused.lastOk == Kreta.parseDate("2026-11-26T09:00:00.000Z"))
        // a paused server is never relied on, whatever its health says
        #expect(try !st("paused", healthy: true, paused: true).get().serves(me) && old.serves(me))
    }

    @Test("when the server sends the notifications, the phone sends none")
    func quietWhenTheServerSends() throws {
        var old = Snapshot(), new = Snapshot()
        old.studentName = "Nagy László"; new.studentName = "Nagy László"; old.updated = budapest(2026, 11, 26)
        new.grades = try grades(gradeJSON("a", 5, 100))
        let some = Notifier.toPost(old: old, new: new, server: false, enabled: { _ in true }, surprise: true, isHidden: { _ in false })
        #expect(!some.isEmpty)
        #expect(Notifier.toPost(old: old, new: new, server: true, enabled: { _ in true }, surprise: true, isHidden: { _ in false }).isEmpty)
    }
}

extension Global {
    // on the main actor like ServerPush.sync: the tasks these tests start run there too, nothing is sent across
    @MainActor @Suite("Server notifications: talking to the server", .serialized)
    final class ServerPushNetwork {
        let base = URL(string: "https://push.test:8446")!
        deinit { Stub.stop() }

        /// Saves every server setting and resets to an ordinary state (logged out, nothing pending); the closure restores it.
        func serverFixture() async -> () -> Void {
            await ServerPush.saving?.value
            let keys = [Pref.serverPush, Pref.serverAccount, Pref.serverClient, Pref.serverVersion, Pref.serverTakeover,
                        Pref.serverTakeoverBasis, Pref.serverTakeoverVersion, Pref.serverTakeoverPrefs, Pref.serverConflict,
                        Pref.surpriseGrades, Pref.serverPause, Pref.serverUnsent] + Notifier.kinds.map(\.key)
            let was = keys.map { ($0, UserDefaults.standard.object(forKey: $0)) }, token = Token.load()
            for k in keys where k != Pref.serverClient && k != Pref.serverVersion { UserDefaults.standard.removeObject(forKey: k) }
            // written, not only removed: a value in a domain the app reads but can't remove from (the simulator's own
            // preferences file, say) would still show through and leave a takeover pending
            UserDefaults.standard.set(false, forKey: Pref.serverTakeover)
            UserDefaults.standard.set(false, forKey: Pref.serverConflict)
            UserDefaults.standard.set(false, forKey: Pref.serverPush)
            Token.delete()
            return {
                Token.delete(); token?.save()
                for (k, v) in was { UserDefaults.standard.set(v, forKey: k) }
            }
        }

        /// The requests so far as "METHOD /path": checked before any body is decoded.
        func trace() -> [String] { Stub.requests.map { "\($0.httpMethod ?? "?") \($0.url?.path ?? "?")" } }

        /// Whether the phone itself would announce a new grade now; false: it leaves that to the server.
        func phoneAnnounces(switchedOn: Bool? = nil) -> Bool {
            var old = Snapshot(), new = Snapshot()
            old.studentName = "x"; new.studentName = "x"; old.updated = budapest(2026, 11, 26)
            new.grades = [grade("n1", 4, on: budapest(2025, 10, 1))]
            let server = ServerPush.isActive(configured: true, switchedOn: switchedOn ?? UserDefaults.standard.bool(forKey: Pref.serverPush))
            return !Notifier.toPost(old: old, new: new, server: server, enabled: { _ in true }, surprise: true, isHidden: { _ in false }).isEmpty
        }

        /// The settings a save carried.
        nonisolated func prefs(_ r: URLRequest) throws -> ServerPush.Prefs {
            try JSONDecoder().decode(ServerPush.Prefs.self, from: try #require(r.httpBody))
        }

        @Test("the fixture clears a pending takeover")
        func fixtureIsolation() async throws {
            let wasPending = UserDefaults.standard.object(forKey: Pref.serverTakeover), token = Token.load()
            let wasOn = UserDefaults.standard.object(forKey: Pref.serverPush)
            defer {
                UserDefaults.standard.set(wasPending, forKey: Pref.serverTakeover); UserDefaults.standard.set(wasOn, forKey: Pref.serverPush)
                Token.delete(); token?.save()
            }
            UserDefaults.standard.set(true, forKey: Pref.serverTakeover)  // seeded: what a leak would leave
            testToken(user: "X").save()
            UserDefaults.standard.set(true, forKey: Pref.serverPush)
            Stub.start { _ in .init(status: 204, body: "") }
            await ServerPush.sync(to: base)
            #expect(trace() == ["GET /api/status"] && Stub.requests.first?.httpBody == nil, "the trigger: \(trace())")
            do {
                let restore = await serverFixture()
                defer { restore() }
                testToken(user: "X").save()
                UserDefaults.standard.set(true, forKey: Pref.serverPush)
                Stub.start { _ in .init(status: 204, body: "") }
                await ServerPush.sync(to: base)
                #expect(trace() == ["PUT /api/prefs"], "an ordinary save: \(trace())")
                let p = try JSONDecoder().decode(ServerPush.Prefs.self, from: try #require(Stub.requests.first?.httpBody))
                #expect(p.takeover == nil && p.basis == nil)
            }
            #expect(UserDefaults.standard.bool(forKey: Pref.serverTakeover), "the seeded takeover is back after the fixture")
        }

        @Test("Settings' delivery row follows each save")
        func deliveryFollowsSaves() async throws {
            let restore = await serverFixture()
            defer { restore() }
            testToken(user: "X").save()
            UserDefaults.standard.set(true, forKey: Pref.serverPush)
            UserDefaults.standard.set(false, forKey: "notifyLessons")  // the server's timetable source is down, but lessons are off
            ServerPush.confirmedAccount = ServerPush.currentAccount
            let healthy = Box([true]), held = Gate(), holdNext = Box(false)
            Stub.start { (r: URLRequest) -> Stub.Reply in
                guard r.url?.path == "/api/status" else { return Stub.Reply(status: 204, body: "") }
                let ok = healthy.value.isEmpty ? true : healthy.value.removeFirst()
                let body = #"{"loggedIn":true,"healthy":\#(ok),"result":"\#(ok ? "ok" : "partial: ok")","account":{"iss":"klik000000001","user":"X"}}"#
                if holdNext.value { holdNext.value = false; return Stub.Reply(body: body, until: { held.isOpen }) }
                return Stub.Reply(body: body)
            }
            let denied = Notifier.blocker(auth: .denied, refresh: .available, lowPower: false)
            let reader = ServerPush.StatusReader()
            func shown() -> ServerPush.Delivery {
                ServerPush.delivery(active: ServerPush.isActive(configured: true, switchedOn: true), status: try? reader.status?.get(),
                                    current: ServerPush.currentAccount, blocker: denied)
            }
            await reader.reload(from: base)  // Settings opens
            #expect(shown() == .init(byServer: true, blocker: nil))

            healthy.value = [false]  // lessons on: the down source now counts
            UserDefaults.standard.set(true, forKey: "notifyLessons")
            await reader.reload(from: base, after: ServerPush.changed(base: base))
            #expect(trace() == ["GET /api/status", "PUT /api/prefs", "GET /api/status"], "read again after the save: \(trace())")
            #expect(shown() == .init(byServer: false, blocker: denied), "the phone sends, and says what stops it")

            healthy.value = [true]  // the source is back; lessons off and on again
            UserDefaults.standard.set(false, forKey: "notifyLessons")
            await reader.reload(from: base, after: ServerPush.changed(base: base))
            #expect(shown().mode == "a szerver (ntfy)", "recovered")

            // two quick toggles: the first one's read answers last (unhealthy, an old verdict), the second one's first
            healthy.value = [false, true]
            holdNext.value = true
            UserDefaults.standard.set(true, forKey: "notifyLessons")
            let first = Task { await reader.reload(from: base, after: ServerPush.changed(base: base)) }
            try await Stub.waitForRequest { $0.url?.path == "/api/status" && Stub.requests.filter { $0.url?.path == "/api/status" }.count >= 4 }
            UserDefaults.standard.set(false, forKey: "notifyLessons")
            await reader.reload(from: base, after: ServerPush.changed(base: base))
            held.release()
            await first.value
            #expect(shown().mode == "a szerver (ntfy)", "the newest read stands, not the older one answering late")
        }

        @Test("#104 only a 204 takes a settings save: a 200 page (a proxy, say) or a 202 confirms nothing")
        func onlyNoContentConfirms() async throws {
            let restore = await serverFixture()
            defer { restore() }
            testToken(user: "P").save()
            UserDefaults.standard.set(true, forKey: Pref.serverPush)
            ServerPush.toggled(on: false); ServerPush.toggled(on: true); UserDefaults.standard.set(false, forKey: Pref.serverTakeover)
            for (status, body) in [(200, "<html><body>Bad gateway page</body></html>"), (202, "")] {
                Stub.start { _ in .init(status: status, body: body) }
                await ServerPush.sync(to: base)
                #expect(ServerPush.confirmedAccount == nil, "HTTP \(status) is no acknowledgement: the phone keeps notifying")
            }
            Stub.start { _ in .init(status: 204, body: "") }
            await ServerPush.sync(to: base)
            #expect(ServerPush.confirmedAccount == ServerPush.Prefs.Account(iss: "klik000000001", user: "P"), "a real 204 confirms")
        }

        @Test("a queued save is dropped once its on-period ends")
        func queuedSaveEndsWithItsPeriod() async throws {
            for change in ["off", "off and on", "logout", "another account"] {
                let restore = await serverFixture()
                defer { restore() }
                testToken(user: "X").save()
                UserDefaults.standard.set(true, forKey: Pref.serverPush)
                let gate = Gate(), n = Counter()
                Stub.start { (r: URLRequest) -> Stub.Reply in
                    if r.url?.path == "/api/status" { return Stub.Reply(body: #"{"loggedIn":true,"generation":0}"#) }
                    if r.httpMethod == "PUT" && n.next() == 0 { return Stub.Reply(status: 204, body: "", until: { gate.isOpen }) }  // PUT 1 held
                    return Stub.Reply(status: 204, body: "")
                }
                let first = Task { await ServerPush.sync(to: base) }
                try await Stub.waitForRequest { $0.httpMethod == "PUT" }
                let queued = ServerPush.changed(base: base)  // a category changed while PUT 1 is out
                #expect(queued != nil)
                var newer: Task<Void, Never>?
                switch change {
                case "logout": Token.delete()
                case "another account": testToken(user: "Y").save()
                default:
                    UserDefaults.standard.set(false, forKey: Pref.serverPush)
                    ServerPush.toggled(on: false)
                    await ServerPush.sync()  // the switch's own sync: the off branch
                    if change == "off and on" {
                        UserDefaults.standard.set(true, forKey: Pref.serverPush)
                        ServerPush.toggled(on: true)
                        newer = Task { await ServerPush.sync(to: base) }  // the switch's sync, as the view starts it
                    }
                }
                #expect(trace() == ["PUT /api/prefs"], "\(change): at the change")
                gate.release()
                await first.value; await queued?.value; await newer?.value
                let after = trace()
                if change == "off and on" {
                    #expect(after == ["PUT /api/prefs", "GET /api/status", "PUT /api/prefs"], "the new period's takeover goes, nothing of the old: \(after)")
                    let last = try JSONDecoder().decode(ServerPush.Prefs.self, from: try #require(Stub.requests.last?.httpBody))
                    #expect(last.takeover == true && last.account?.user == "X")
                } else {
                    #expect(after == ["PUT /api/prefs"], "\(change): the queued save never started: \(after)")
                    #expect(ServerPush.confirmedAccount == nil, "\(change): the answer in flight doesn't count")
                }
                if change == "another account" {  // Y's own save, asked after the change, goes
                    await ServerPush.sync(to: base)
                    #expect(trace() == ["PUT /api/prefs", "PUT /api/prefs"])
                    let y = try JSONDecoder().decode(ServerPush.Prefs.self, from: try #require(Stub.requests.last?.httpBody))
                    #expect(y.account?.user == "Y" && ServerPush.confirmedAccount?.user == "Y")
                }
            }
        }

        @Test("phone and server on different accounts: no duplicates")
        func otherAccountOnTheServer() async throws {
            let restore = await serverFixture()
            defer { restore() }
            UserDefaults.standard.set(true, forKey: Pref.serverPush)  // the switch on: only then is anything confirmed
            testToken(user: "B").save()
            var old = Snapshot(), new = Snapshot()
            old.studentName = "B"; new.studentName = "B"; old.updated = budapest(2026, 11, 26)
            new.grades = try grades(gradeJSON("b9", 4, 100))
            let alerts = {
                Notifier.toPost(old: old, new: new, server: ServerPush.isActive(configured: true, switchedOn: true),
                                enabled: { _ in true }, surprise: true, isHidden: { _ in false })
            }

            Stub.start { _ in .init(status: 409, body: "") }  // the server polls A
            await ServerPush.sync(to: base)
            #expect(trace() == ["PUT /api/prefs"], "an ordinary save: \(trace())")
            #expect(alerts().map(\.title) == ["Új jegy érkezett"], "the phone announces B's grade itself")

            Stub.start { _ in .init(status: 204, body: "") }  // the server logged in to B
            await ServerPush.sync(to: base)
            #expect(trace() == ["PUT /api/prefs"], "an ordinary save: \(trace())")
            #expect(alerts().isEmpty, "the server sends it: the phone doesn't, no second one")

            Stub.start { _ in .init(status: 500, body: "") }  // the server down for a while: the last word stands
            await ServerPush.sync(to: base)
            #expect(trace() == ["PUT /api/prefs"], "an ordinary save: \(trace())")
            #expect(alerts().isEmpty)
        }

        @Test("settings saves go one at a time, in order")
        func savesInOrder() async throws {
            let restore = await serverFixture()
            defer { restore() }
            UserDefaults.standard.set(true, forKey: Pref.serverPush)
            testToken(user: "B").save()
            let gate = Gate(), first = Gate()
            Stub.start { _ in
                if !first.isOpen { first.release(); return .init(status: 204, body: "", until: { gate.isOpen }) }
                return .init(status: 204, body: "")
            }
            UserDefaults.standard.set(false, forKey: Pref.surpriseGrades)  // the user's earlier choice
            let old = Task { await ServerPush.sync(to: base) }
            try await Stub.waitForRequest()
            UserDefaults.standard.set(true, forKey: Pref.surpriseGrades)  // the latest choice: hide the values
            let newer = Task { await ServerPush.sync(to: base) }
            let newest = Task { await ServerPush.sync(to: base) }
            try await Task.sleep(for: .milliseconds(300))  // a second request would have gone out by now
            #expect(Stub.requests.count == 1, "nothing else sent while one is open")
            gate.release()
            await old.value; await newer.value; await newest.value
            #expect(trace() == ["PUT /api/prefs", "PUT /api/prefs"], "two ordinary saves, nothing else")
            let bodies = try Stub.requests.map(prefs)
            #expect(bodies.map(\.surprise) == [false, true], "the open one, then only the latest: the server's last write is the latest choice")
            // numbered for the server too, which keeps the newer one if an older save lands late (a slow hop, a restart)
            let client = try #require(UserDefaults.standard.string(forKey: Pref.serverClient))
            #expect(bodies.map(\.client) == [client, client])
            let v = bodies.compactMap(\.version)
            #expect(v.count == 2 && v[1] > v[0] && UserDefaults.standard.integer(forKey: Pref.serverVersion) == v[1], "kept on the phone: a restart counts on")
            #expect(ServerPush.confirmedAccount == ServerPush.Prefs.Account(iss: "klik000000001", user: "B"))
        }

        @Test("another installation active (412): no auto resend")
        func otherInstallation() async throws {
            let restore = await serverFixture()
            defer { restore() }
            testToken(user: "B").save()
            UserDefaults.standard.set(true, forKey: Pref.serverPush)
            ServerPush.toggled(on: false); ServerPush.toggled(on: true); UserDefaults.standard.set(false, forKey: Pref.serverTakeover)  // on, no takeover pending

            Stub.start { _ in .init(status: 412, body: "") }
            await ServerPush.sync(to: base)
            #expect(Stub.requests.count == 1, "not sent again on its own, with or without taking over")
            #expect(try prefs(Stub.requests.at(0)).takeover == nil)
            #expect(ServerPush.confirmedAccount == ServerPush.Prefs.Account(iss: "klik000000001", user: "B") && !phoneAnnounces(switchedOn: true),
                    "the server polls this account: it sends the notification, the phone doesn't (no double)")
            #expect(ServerPush.conflict != nil, "Settings says another installation's settings apply")

            ServerPush.toggled(on: true)  // the user turns the switch on here: this phone takes over
            let status = { (r: URLRequest) -> Stub.Reply? in r.url?.path == "/api/status" ? .init(body: #"{"loggedIn":true,"generation":0}"#) : nil }
            Stub.start { status($0) ?? .init(status: 400, body: "") }  // a server from before this protocol
            await ServerPush.sync(to: base)
            #expect(UserDefaults.standard.bool(forKey: Pref.serverTakeover), "still to do: kept for the next save")
            Stub.start { status($0) ?? .init(status: 204, body: "") }
            await ServerPush.sync(to: base)
            #expect(try prefs(#require(Stub.requests.last)).takeover == true && ServerPush.conflict == nil)
            Stub.start { _ in .init(status: 204, body: "") }
            await ServerPush.sync(to: base)
            #expect(try prefs(Stub.requests.at(0)).takeover == nil, "taken over once; ordinary saves after it")
        }

        @Test("a takeover is bound to the generation at switch-on")
        func takeoverKeepsItsIdentity() async throws {
            let restore = await serverFixture()
            defer { restore() }
            testToken(user: "X").save()
            UserDefaults.standard.set(true, forKey: Pref.serverPush)
            let puts = { Stub.requests.filter { $0.httpMethod == "PUT" } }
            var generation = 0
            func serve(put: @escaping (ServerPush.Prefs) -> Stub.Reply) {
                Stub.start { r in
                    if r.url?.path == "/api/status" { return .init(body: #"{"loggedIn":true,"generation":\#(generation)}"#) }
                    guard let prefs = try? JSONDecoder().decode(ServerPush.Prefs.self, from: r.httpBody ?? Data()) else { return .init(status: 400, body: "") }
                    return put(prefs)
                }
            }

            ServerPush.toggled(on: true)  // the user's switch-on here, while generation 0 is the server's
            serve { _ in .init(status: 502, body: "") }  // the server took it, the answer was lost on the way
            await ServerPush.sync(to: base)
            let first = try prefs(try #require(puts().first))
            #expect(first.takeover == true && first.basis == 0)
            #expect(UserDefaults.standard.bool(forKey: Pref.serverTakeover), "still to do")

            generation = 2  // Y took over meanwhile; then X syncs with no new switch-on (the store re-read: a restart)
            serve { p in p.basis == 2 ? .init(status: 204, body: "") : .init(status: 412, body: "") }
            await ServerPush.sync(to: base)
            let again = try prefs(try #require(puts().first))
            #expect(again.version == first.version && again.basis == 0 && again.takeover == true, "the same operation, not re-decided")
            #expect(!Stub.requests.contains { $0.url?.path == "/api/status" }, "its generation isn't read again")
            #expect(!UserDefaults.standard.bool(forKey: Pref.serverTakeover), "refused: it's over, no retry")
            #expect(ServerPush.conflict != nil && !phoneAnnounces(switchedOn: true), "Settings tells; the server sends this account's notifications")

            serve { _ in .init(status: 204, body: "") }
            await ServerPush.sync(to: base)
            #expect(try prefs(try #require(puts().first)).takeover == nil, "an ordinary save after it, no takeover")

            ServerPush.toggled(on: true)  // the user takes it back deliberately: decided on what the server says now
            serve { p in p.basis == 2 ? .init(status: 204, body: "") : .init(status: 412, body: "") }
            await ServerPush.sync(to: base)
            #expect(try prefs(try #require(puts().first)).basis == 2 && ServerPush.conflict == nil)
            #expect(!UserDefaults.standard.bool(forKey: Pref.serverTakeover))
        }

        @Test("a lost takeover is resent as it was")
        func takeoverRetryKeepsItsPayload() async throws {
            let restore = await serverFixture()
            defer { restore() }
            testToken(user: "X").save()
            UserDefaults.standard.set(true, forKey: Pref.serverPush)
            UserDefaults.standard.set(false, forKey: Pref.surpriseGrades)
            let puts = { try Stub.requests.filter { $0.httpMethod == "PUT" }.map(self.prefs) }
            // as server/push keeps them: the newest version wins, the same one again is already had (204, unchanged)
            let stored = Box<ServerPush.Prefs?>(nil), lost = Box(true)
            Stub.start { r in
                if r.url?.path == "/api/status" { return .init(body: #"{"loggedIn":true,"generation":0}"#) }
                guard let p = try? JSONDecoder().decode(ServerPush.Prefs.self, from: r.httpBody ?? Data()) else { return .init(status: 400, body: "") }
                if (p.version ?? 0) > (stored.value?.version ?? 0) { stored.value = p }
                return .init(status: lost.value ? 502 : 204, body: "")
            }

            ServerPush.toggled(on: true)
            await ServerPush.sync(to: base)  // taken, its answer lost on the way
            let first = try #require(try puts().first)
            #expect(first.takeover == true && first.basis == 0 && first.surprise == false)

            UserDefaults.standard.set(true, forKey: Pref.surpriseGrades)  // the user changes a setting meanwhile
            lost.value = false
            Stub.start(Stub.route)  // a fresh request log, the same server
            await ServerPush.sync(to: base)
            let sent = try puts()
            #expect(sent.count == 2, "\(sent)")
            #expect(sent.first == first, "the takeover again, exactly as it went the first time")
            let after = try #require(sent.last)
            #expect(after.takeover == nil && after.basis == nil && after.surprise == true && (after.version ?? 0) > (first.version ?? 0),
                    "then the newer setting, as an ordinary higher-numbered save")
            #expect(stored.value?.surprise == true && stored.value?.version == after.version, "the server ends with the newer setting")
            #expect(!UserDefaults.standard.bool(forKey: Pref.serverTakeover) && ServerPush.conflict == nil)
            #expect(UserDefaults.standard.object(forKey: Pref.serverTakeoverPrefs) == nil, "the operation is over")

            Stub.start(Stub.route)
            await ServerPush.sync(to: base)
            #expect(try puts().map(\.takeover) == [nil], "nothing pending: one ordinary save")
        }

        @Test("notification settings reach the server at once")
        func settingChangedGoesAtOnce() async throws {
            let restore = await serverFixture()
            defer { restore() }
            testToken(user: "X").save()
            UserDefaults.standard.set(true, forKey: Pref.serverPush)
            Stub.start { _ in .init(status: 204, body: "") }
            UserDefaults.standard.set(false, forKey: "notifyGrades")
            await ServerPush.changed(base: base)?.value
            #expect(try Stub.requests.map(prefs).map { $0.kinds["notifyGrades"] } == [false])
            Stub.start(Stub.route)
            UserDefaults.standard.set(false, forKey: Pref.surpriseGrades)
            let a = ServerPush.changed(base: base)
            UserDefaults.standard.set(true, forKey: Pref.surpriseGrades)  // flipped back at once: the newest goes
            await ServerPush.changed(base: base)?.value
            await a?.value
            #expect(try Stub.requests.map(prefs).last?.surprise == true)
            UserDefaults.standard.set(false, forKey: Pref.serverPush)
            Stub.start(Stub.route)
            #expect(ServerPush.changed(base: base) == nil && Stub.requests.isEmpty, "switched off: nothing goes")
        }

        @Test("#200 switching on: the status shown is read once the takeover save is answered (204, 412, 409, no answer); quick toggles")
        func switchOnReadsAfterTheSave() async throws {
            let restore = await serverFixture()
            defer { restore() }
            testToken(user: "X").save()
            let answer = Box(204), saved = Box(false), gate = Box(Gate())
            let route: (URLRequest) -> Stub.Reply = { r in
                if r.url?.path == "/api/status" {  // the server's health depends on the settings it has saved
                    return .init(body: #"{"loggedIn":true,"generation":0,"healthy":\#(saved.value),"result":"ok","account":{"iss":"klik000000001","user":"X"}}"#)
                }
                let g = gate.value
                return .init(status: answer.value, body: "", until: { g.isOpen })
            }
            let reader = ServerPush.StatusReader()
            func shown() -> String {
                ServerPush.delivery(active: ServerPush.isActive(configured: true, switchedOn: UserDefaults.standard.bool(forKey: Pref.serverPush)),
                                    status: try? reader.status?.get(), current: ServerPush.currentAccount, blocker: nil).mode
            }
            func puts() -> Int { Stub.requests.filter { $0.httpMethod == "PUT" }.count }
            /// Off, then on with the takeover's PUT held back while the status could already be read.
            func switchOn(_ code: Int) async throws {
                UserDefaults.standard.set(false, forKey: Pref.serverPush)
                await ServerPush.switched(on: false, base: base, reader: reader)?.value
                await ServerPush.saving?.value
                (answer.value, saved.value, gate.value) = (code, false, Gate())
                Stub.start(route)
                UserDefaults.standard.set(true, forKey: Pref.serverPush)
                let on = ServerPush.switched(on: true, base: base, reader: reader)
                try await Stub.waitForRequest { $0.httpMethod == "PUT" }
                try await Task.sleep(for: .milliseconds(100))  // a status read not waiting for the save would land now
                if code == 204 { saved.value = true }
                gate.value.release()
                await on?.value
            }
            try await switchOn(204)
            #expect(shown() == "a szerver (ntfy)" && ServerPush.conflict == nil, "the saved settings' status: \(trace())")
            #expect(trace() == ["GET /api/status", "PUT /api/prefs", "GET /api/status"] && puts() == 1, "one upload, read after it: \(trace())")
            try await switchOn(412)
            #expect(ServerPush.conflict != nil, "another installation's settings: said as soon as it shows")
            try await switchOn(409)
            #expect(shown() == "ez a telefon" && ServerPush.confirmedAccount == nil, "it polls another account")
            try await switchOn(500)
            #expect(shown() == "ez a telefon" && UserDefaults.standard.bool(forKey: Pref.serverTakeover), "no answer: still to take over")

            // on (held), off, on: only the last switch-on counts, and what shows is read after its save
            try await switchOn(204)
            (saved.value, gate.value) = (false, Gate())
            Stub.start(route)
            let first = ServerPush.switched(on: true, base: base, reader: reader)
            try await Stub.waitForRequest { $0.httpMethod == "PUT" }
            UserDefaults.standard.set(false, forKey: Pref.serverPush)
            ServerPush.switched(on: false, base: base, reader: reader)
            UserDefaults.standard.set(true, forKey: Pref.serverPush)
            let second = ServerPush.switched(on: true, base: base, reader: reader)
            saved.value = true
            gate.value.release()
            await first?.value
            await second?.value
            #expect(shown() == "a szerver (ntfy)" && puts() == 2, "the held save and the last one's: \(trace())")
        }

        /// A server that knows the pause (or, `old`, one that doesn't), keeping its settings as poll.mjs does.
        final class FakeServer: @unchecked Sendable {
            var old = false, user = "X", active: String?, version = 0, paused = false, generation = 0, down = false, loseAnswer = false, signedOut = false
            var gate: Gate?
            func start() {
                Stub.start { [self] r in
                    if down { return .init(status: 502, body: "") }
                    if signedOut { return r.url?.path == "/api/status" ? .init(body: #"{"loggedIn":false,"account":null,"features":["pause"],"paused":false,"state":"loggedOut","healthy":false}"#) : .init(status: 409, body: "") }
                    if r.url?.path == "/api/status" {
                        let more = old ? "" : #","features":["pause"],"paused":\#(paused),"state":"\#(paused ? "paused" : "ok")""#
                        return .init(body: #"{"loggedIn":true,"generation":\#(generation),"healthy":\#(!paused),"account":{"iss":"klik000000001","user":"\#(user)"}\#(more)}"#)
                    }
                    let p = Self.body(r), code = take(p), g = gate
                    return .init(status: loseAnswer ? 502 : code, body: "", until: { g?.isOpen ?? true })
                }
            }
            private func take(_ p: [String: Any]) -> Int {
                if old, p["paused"] != nil { return 400 }
                if (p["account"] as? [String: String])?["user"] != user { return 409 }
                let client = p["client"] as? String, v = p["version"] as? Int ?? 0
                if active == client, version >= v { return 204 }
                if p["takeover"] as? Bool == true {
                    guard p["basis"] as? Int == generation else { return 412 }
                    generation += 1
                } else if active != nil, active != client { return 412 }
                (active, version, paused) = (client, v, p["paused"] as? Bool == true)
                return 204
            }
            static func body(_ r: URLRequest) -> [String: Any] { (try? JSONSerialization.jsonObject(with: r.httpBody ?? Data())) as? [String: Any] ?? [:] }
            var puts: [[String: Any]] { Stub.requests.filter { $0.httpMethod == "PUT" }.map(Self.body) }
        }

        /// The Settings switch as the view does it: the stored value, then `switched`.
        func flip(_ on: Bool, _ reader: ServerPush.StatusReader) -> Task<Void, Never>? {
            UserDefaults.standard.set(on, forKey: Pref.serverPush)
            return ServerPush.switched(on: on, base: base, reader: reader)
        }

        @Test("#219 switching off pauses the server; on resumes it; quick flips end on the last one")
        func switchOffPauses() async throws {
            let restore = await serverFixture()
            defer { restore() }
            testToken(user: "X").save()
            let server = FakeServer(), reader = ServerPush.StatusReader()
            server.start()
            await flip(true, reader)?.value
            #expect(!server.paused && server.active != nil && server.puts.allSatisfy { $0["paused"] == nil }, "an ordinary save never carries the new field")
            await flip(false, reader)?.value
            #expect(server.paused, "\(trace())")
            await flip(true, reader)?.value
            #expect(!server.paused)
            for (flips, paused) in [([false, true, false], true), ([false, true], false), ([true, false, true], false), ([true, false], true)] {
                let gate = Gate()
                server.gate = gate
                let tasks = flips.map { flip($0, reader) }
                try await Task.sleep(for: .milliseconds(50))
                gate.release()
                for t in tasks { await t?.value }
                server.gate = nil
                #expect(server.paused == paused, "\(flips)")
            }
        }

        @Test("#219 a pause not taken is kept and tried again: unreachable, its answer lost, an older server updated later, a signed-out one signed in")
        func pauseIsRetried() async throws {
            for problem in ["down", "lost", "old", "signedOut"] {
                let restore = await serverFixture()
                defer { restore() }
                testToken(user: "X").save()
                let server = FakeServer(), reader = ServerPush.StatusReader()
                server.start()
                await flip(true, reader)?.value
                (server.down, server.loseAnswer, server.old, server.signedOut) = (problem == "down", problem == "lost", problem == "old", problem == "signedOut")
                server.start()
                await flip(false, reader)?.value
                if problem == "old" { #expect(server.puts.isEmpty, "the field isn't sent to a server that doesn't say it knows it") }
                (server.down, server.loseAnswer, server.old, server.signedOut) = (false, false, false, false)
                await ServerPush.sync(to: base)  // an ordinary save asked for with the switch off: nothing goes
                await ServerPush.retryPause(to: base)
                #expect(server.paused, "\(problem): \(trace())")
                Stub.start(Stub.route)
                await ServerPush.retryPause(to: base)
                #expect(trace().isEmpty, "\(problem): taken, nothing more to send")
            }
        }

        @Test("#219 another installation's or account's server isn't paused from here; a logout forgets the pause")
        func pauseOnlyOurs() async throws {
            for who in ["installation", "account", "logout"] {
                let restore = await serverFixture()
                defer { restore() }
                testToken(user: "X").save()
                let server = FakeServer(), reader = ServerPush.StatusReader()
                server.start()
                await flip(true, reader)?.value
                switch who {
                case "installation": (server.active, server.generation) = ("Y", 2)
                case "account": server.user = "B"
                default: server.down = true
                }
                await flip(false, reader)?.value
                #expect(!server.paused, "\(who)")
                if who == "logout" {
                    server.down = false
                    ServerPush.toggled(on: false)  // what logging out does (AppStore.clearAccountData)
                    testToken(user: "B").save()
                    server.user = "B"
                }
                server.start()
                await ServerPush.retryPause(to: base)
                #expect(!server.paused && server.puts.isEmpty, "\(who): not tried again: \(trace())")
            }
        }

        @Test("a stale held takeover is refused")
        func heldTakeover() async throws {
            let restore = await serverFixture()
            defer { restore() }
            testToken(user: "X").save()
            UserDefaults.standard.set(true, forKey: Pref.serverPush)
            ServerPush.toggled(on: true)
            let gate = Gate(), takenOver = Gate()
            Stub.start { r in
                if r.url?.path == "/api/status" { return .init(body: #"{"loggedIn":true,"generation":0}"#) }
                // held on the way; by the time it lands Y has taken over generation 0
                return .init(status: 412, body: "", until: { gate.isOpen && takenOver.isOpen })
            }
            let x = Task { await ServerPush.sync(to: base) }
            try await Stub.waitForRequest { $0.httpMethod == "PUT" }
            takenOver.release(); gate.release()
            await x.value
            #expect(!UserDefaults.standard.bool(forKey: Pref.serverTakeover) && ServerPush.conflict != nil)
            #expect(Stub.requests.filter { $0.httpMethod == "PUT" }.count == 1, "not sent again on its own")
        }

        @Test("an old on-period's 204 doesn't quiet the phone")
        func offOnWithAnOldAnswer() async throws {
            let restore = await serverFixture()
            defer { restore() }
            testToken(user: "B").save()
            UserDefaults.standard.set(true, forKey: Pref.serverPush)
            let g1 = Gate(), g2 = Gate(), first = Gate()
            Stub.start { _ in
                if !first.isOpen { first.release(); return .init(status: 204, body: "", until: { g1.isOpen }) }
                return .init(status: 409, body: "", until: { g2.isOpen })  // by now the server polls another account
            }
            let oldSave = Task { await ServerPush.sync(to: base) }
            try await Stub.waitForRequest()
            UserDefaults.standard.set(false, forKey: Pref.serverPush); await ServerPush.sync()  // off (Settings' toggle)
            UserDefaults.standard.set(true, forKey: Pref.serverPush)                            // on again
            let newSave = Task { await ServerPush.sync(to: base) }
            g1.release(); await oldSave.value
            #expect(ServerPush.confirmedAccount == nil && phoneAnnounces(), "between the old 204 and the new 409: still the phone's own")
            g2.release(); await newSave.value
            #expect(ServerPush.confirmedAccount == nil && phoneAnnounces(), "after the new 409")
        }

        @Test("a late answer never undoes a newer one")
        func lateAnswers() async throws {
            let restore = await serverFixture()
            defer { restore() }
            UserDefaults.standard.set(true, forKey: Pref.serverPush)
            let account = { (u: String) in ServerPush.Prefs.Account(iss: "klik000000001", user: u) }
            /// The first request waits for `gate` and answers `first`; later ones answer `then` at once.
            func serve(first: Int, then: Int, gate: Gate) {
                let seen = Gate()
                Stub.start { _ in
                    if !seen.isOpen { seen.release(); return .init(status: first, body: "", until: { gate.isOpen }) }
                    return .init(status: then, body: "")
                }
            }

            // A's old 409 lands after B's 204
            testToken(user: "A").save()
            var gate = Gate()
            serve(first: 409, then: 204, gate: gate)
            var late = Task { await ServerPush.sync(to: base) }
            try await Stub.waitForRequest()
            testToken(user: "B").save()
            var next = Task { await ServerPush.sync(to: base) }  // goes out once A's is answered
            gate.release(); await late.value; await next.value
            #expect(ServerPush.confirmedAccount == account("B") && !phoneAnnounces(), "A's 409 didn't count for B; B's 204 stands: no double")

            // the same account: an old 204 lands after a newer 409
            gate = Gate()
            serve(first: 204, then: 409, gate: gate)
            late = Task { await ServerPush.sync(to: base) }
            try await Stub.waitForRequest()
            next = Task { await ServerPush.sync(to: base) }
            gate.release(); await late.value; await next.value
            #expect(ServerPush.confirmedAccount == nil && phoneAnnounces(), "the newer refusal stands: the phone announces")

            // logged out while waiting
            gate = Gate()
            serve(first: 204, then: 204, gate: gate)
            late = Task { await ServerPush.sync(to: base) }
            try await Stub.waitForRequest()
            Token.delete()
            gate.release(); await late.value
            #expect(ServerPush.confirmedAccount == nil)

            // the switch went off while waiting, then on again
            testToken(user: "B").save()
            gate = Gate()
            serve(first: 204, then: 409, gate: gate)
            late = Task { await ServerPush.sync(to: base) }
            try await Stub.waitForRequest()
            UserDefaults.standard.set(false, forKey: Pref.serverPush)
            gate.release(); await late.value
            #expect(ServerPush.confirmedAccount == nil, "switched off: no confirmation kept for later")
            UserDefaults.standard.set(true, forKey: Pref.serverPush)
            #expect(phoneAnnounces(), "on again, not confirmed yet: the phone announces")
        }

        @Test("settings name their KRÉTA account")
        func settingsCarryTheAccount() throws {
            let saved = Token.load()
            defer { Token.delete(); saved?.save() }
            testToken(institute: "klik000000001", user: "diakA").save()
            let p = ServerPush.current()
            #expect(p.account == ServerPush.Prefs.Account(iss: "klik000000001", user: "diakA"))
            let json = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(p)) as? [String: Any])
            #expect((json["account"] as? [String: String]) == ["iss": "klik000000001", "user": "diakA"], "the shape poll.mjs checks")
        }

        @Test("the settings are a PUT of JSON to /api/prefs; a refusal is an error")
        func upload() async throws {
            Stub.start { _ in .init(status: 204, body: "") }
            let p = ServerPush.Prefs(kinds: [:], surprise: false, subjects: [:], teachers: ["Kiss Anna": "Anna néni"], hidden: [])
            try await ServerPush.upload(p, to: base)
            let r = try #require(Stub.requests.last)
            #expect(r.httpMethod == "PUT" && r.url?.absoluteString == "https://push.test:8446/api/prefs")
            #expect(r.value(forHTTPHeaderField: "content-type") == "application/json")
            #expect(try JSONDecoder().decode(ServerPush.Prefs.self, from: try #require(r.httpBody)) == p)

            Stub.start { _ in .init(status: 403, body: "") }
            await #expect(throws: (any Error).self) { try await ServerPush.upload(p, to: self.base) }
        }

        @Test("the test button: a POST to /api/test; a refusal (ntfy down: 502) is an error")
        func sendTest() async throws {
            Stub.start { _ in .init(status: 204, body: "") }
            try await ServerPush.sendTest(to: base)
            let r = try #require(Stub.requests.last)
            #expect(r.httpMethod == "POST" && r.url?.absoluteString == "https://push.test:8446/api/test")
            Stub.start { _ in .init(status: 502, body: "") }
            await #expect(throws: (any Error).self) { try await ServerPush.sendTest(to: self.base) }
        }

        @Test("status: signed in or not")
        func status() async throws {
            Stub.start { _ in .init(body: #"{"lastPoll":"2026-11-26T21:39:32.027Z","result":"ok","loggedIn":true}"#) }
            let s = try await ServerPush.status(from: base)
            #expect(s.loggedIn)
            #expect(Stub.paths() == ["/api/status"])

            Stub.start { _ in .init(body: #"{"loggedIn":false}"#) }   // just started, not polled yet
            let fresh = try await ServerPush.status(from: base)
            #expect(!fresh.loggedIn)
        }

        @Test("server down: the phone notifies again")
        func serverDownPhoneAnnounces() async {
            Stub.start { _ in .init(status: 503, body: "") }
            #expect(await !ServerPush.servesNow(base: base, active: true), "no answer: the phone's own come back")
            #expect(Stub.paths() == ["/api/status"], "one observation, the authenticated one")
            let restore = await serverFixture()
            defer { restore() }
            testToken(user: "A").save()
            Stub.start { _ in .init(body: Self.polling("A")) }
            #expect(await ServerPush.servesNow(base: base, active: true), "it polls this account well: the phone stays quiet, no double")
            Stub.start { _ in .init(body: Self.polling("A")) }
            #expect(await !ServerPush.servesNow(base: base, active: false))
            #expect(Stub.requests.isEmpty, "not in charge: not even asked")
        }

        /// A kind switched on while the server couldn't be reached: it's back, but still has the old settings.
        @Test("settings the server hasn't had: the phone notifies")
        func unsentSettingsPhoneAnnounces() async {
            let restore = await serverFixture()
            defer { restore() }
            testToken(user: "A").save()
            UserDefaults.standard.set(true, forKey: Pref.serverUnsent)
            Stub.start { _ in .init(body: Self.polling("A")) }
            #expect(await !ServerPush.servesNow(base: base, active: true))
        }

        static func polling(_ user: String, healthy: Bool = true) -> String {
            #"{"loggedIn":true,"account":{"iss":"klik000000001","user":"\#(user)"},"generation":0,"healthy":\#(healthy)}"#
        }

        @Test("server on another account: the phone notifies again")
        func healthyServerOnAnotherAccount() async {
            let restore = await serverFixture()
            defer { restore() }
            testToken(user: "A").save()
            Stub.start { _ in .init(body: Self.polling("B")) }
            #expect(await !ServerPush.servesNow(base: base, active: true), "its good polls are B's: A's news would be lost")
        }

        @Test("health and account come from one answer")
        func oneObservation() async {
            let restore = await serverFixture()
            defer { restore() }
            testToken(user: "A").save()
            // B polled well (/health ok), then the server was signed in to A, which it hasn't polled yet
            Stub.start { r in r.url?.path == "/health" ? .init(status: 200, body: "ok") : .init(body: Self.polling("A", healthy: false)) }
            #expect(await !ServerPush.servesNow(base: base, active: true), "A switched in between: not confirmed healthy for A")
            // the server says unhealthy for A: a same-account relogin not polled yet, or no good poll for an hour
            // (which of the two is the server's call, poll.test.mjs)
            Stub.start { _ in .init(body: Self.polling("A", healthy: false)) }
            #expect(await !ServerPush.servesNow(base: base, active: true), "same-account relogin or stale")
            // a server from before this answer said nothing about health: unknown is not healthy
            Stub.start { _ in .init(body: #"{"loggedIn":true,"account":{"iss":"klik000000001","user":"A"},"generation":0}"#) }
            #expect(await !ServerPush.servesNow(base: base, active: true), "no verdict: the phone announces")
            // unreachable (tailscale serve answers 502 with the server down), or garbage
            Stub.start { _ in .init(status: 502, body: "") }
            #expect(await !ServerPush.servesNow(base: base, active: true), "unreachable")
            Stub.start { _ in .init(body: "<html>") }
            #expect(await !ServerPush.servesNow(base: base, active: true), "not its answer")
            // recovery: a good poll of A's login
            Stub.start { _ in .init(body: Self.polling("A")) }
            #expect(await ServerPush.servesNow(base: base, active: true), "A confirmed healthy: the server sends")
        }

        /// poll.mjs: an alert ntfy refused or timed out makes /api/status unhealthy until a poll delivers them all.
        @Test("undelivered alerts: the phone notifies")
        func undeliveredPhoneAnnounces() async throws {
            let restore = await serverFixture()
            defer { restore() }
            testToken(user: "A").save()
            Stub.start { _ in .init(body: #"{"lastPoll":"2026-11-26T09:05:00.000Z","result":"Error: ntfy: HTTP 500","lastOk":"2026-11-26T09:00:00.000Z","missing":false,"undelivered":true,"loggedIn":true,"account":{"iss":"klik000000001","user":"A"},"generation":0,"healthy":false}"#) }
            let server = await ServerPush.servesNow(base: base, active: true)
            #expect(!server)
            var old = Snapshot(), new = Snapshot()
            old.studentName = "Nagy László"; new.studentName = "Nagy László"; old.updated = budapest(2026, 11, 26)
            new.grades = try grades(gradeJSON("a", 5, 100))
            let posted = Notifier.toPost(old: old, new: new, server: server, enabled: { _ in true }, surprise: false, isHidden: { _ in false })
            #expect(posted.map(\.id) == ["grades"])
            Stub.start { _ in .init(body: Self.polling("A")) }
            #expect(await ServerPush.servesNow(base: base, active: true), "delivering again: the phone stays quiet")
        }

        /// poll.mjs: a poll that missed a timetable week makes /api/status unhealthy until a full poll.
        @Test("a missed timetable week: the phone notifies")
        func partialPollPhoneAnnounces() async {
            let restore = await serverFixture()
            defer { restore() }
            testToken(user: "A").save()
            Stub.start { _ in .init(body: #"{"lastPoll":"2026-11-26T09:05:00.000Z","result":"partial: 1 sent","lastOk":"2026-11-26T09:00:00.000Z","missing":true,"loggedIn":true,"account":{"iss":"klik000000001","user":"A"},"generation":0,"healthy":false}"#) }
            let server = await ServerPush.servesNow(base: base, active: true)
            #expect(!server, "a week missed: the server isn't relied on")
            var old = Snapshot(), new = Snapshot()
            old.studentName = "Nagy László"; new.studentName = "Nagy László"; old.updated = Date()
            let day = Date().startOfDay.adding(days: 7)
            old.lessons = [lesson("a", day: day, from: 480)]
            new.lessons = [lesson("a", day: day, from: 480, substitute: "Fekete Lili")]
            let posted = Notifier.toPost(old: old, new: new, server: server, enabled: { _ in true }, surprise: false, isHidden: { _ in false })
            #expect(posted.map(\.id) == ["substituted"])
            Stub.start { _ in .init(body: Self.polling("A")) }
            #expect(await ServerPush.servesNow(base: base, active: true), "a full poll again: the phone stays quiet")
        }

        @Test("switched off during a takeover read: nothing sent")
        func offDuringTakeoverStatus() async throws {
            let restore = await serverFixture()
            defer { restore() }
            testToken(user: "X").save()
            UserDefaults.standard.set(true, forKey: Pref.serverPush)
            ServerPush.toggled(on: true)
            let gate = Gate()
            Stub.start { r in
                r.url?.path == "/api/status" ? .init(body: #"{"loggedIn":true,"generation":0}"#, until: { gate.isOpen }) : .init(status: 204, body: "")
            }
            let x = Task { await ServerPush.sync(to: base) }
            try await Stub.waitForRequest { $0.url?.path == "/api/status" }
            UserDefaults.standard.set(false, forKey: Pref.serverPush)  // the user switches it off meanwhile
            ServerPush.toggled(on: false)
            gate.release()
            await x.value
            #expect(Stub.requests.filter { $0.httpMethod == "PUT" }.isEmpty, "no takeover after the switch went off")
        }
    }
}

@Suite("Links into the app")
struct AppLinkTests {
    #if DEBUG
    @Test("the UI tests' start link: the demo's own settings, nothing else; no other link starts one")
    @MainActor func demoStart() throws {
        let env = { (s: String) in URL(string: s).flatMap(DemoStart.environment) }
        #expect(env("firka://debug/start?FIRKA_DEMO=stats&FIRKA_HOME_NOW=2026-12-22T10:00:00%2B01:00&PATH=/x") == ["FIRKA_DEMO": "stats", "FIRKA_HOME_NOW": "2026-12-22T10:00:00+01:00"])
        #expect(env("firka://debug/start?FIRKA_HOME_NOW=x") == nil && env("firka://debug/switch-account?FIRKA_DEMO=1") == nil && env("firka://more/start?FIRKA_DEMO=1") == nil)
        let typed = DemoStart.arguments(["-rounding1", "<real>0.75</real>", "-timetableRoom", "<false/>", "-timetableMonth", "YES"])
        #expect(typed["rounding1"] as? Double == 0.75 && typed["timetableRoom"] as? Bool == false && typed["timetableMonth"] as? String == "YES", "typed as at a launch")
    }
    #endif

    /// server/push/links.json: where each of the server's alerts opens the app (poll.mjs's tests check its side).
    /// Copied into this test bundle only (FirkaTests' Resources phase), not into the app or the widget.
    struct Contract: Decodable { var alert: String; var url: String; var tab: String; var page: String?; var day: String? }
    private final class TestBundle {}

    /// "2026-12-02" → that day's midnight in Budapest, from the digits: not through Shared.dayFormat, which
    /// AppTab.day itself uses, so a mistake there can't make both sides agree.
    private func budapestDay(_ text: String) throws -> Date {
        let p = text.split(separator: "-").compactMap { Int($0) }
        try #require(p.count == 3, "\(text)")
        return budapest(p[0], p[1], p[2])
    }

    @Test("the server's notification links open the tab, list and day links.json says")
    func serverContract() throws {
        let file = try #require(Bundle(for: TestBundle.self).url(forResource: "links", withExtension: "json"),
                                "links.json is in FirkaTests' resources")
        let cases = try JSONDecoder().decode([Contract].self, from: Data(contentsOf: file))
        #expect(!cases.isEmpty)
        for c in cases {
            let url = try #require(URL(string: c.url))
            #expect(AppTab(url: url)?.rawValue == c.tab, "\(c.alert)")
            #expect(AppTab.page(url).map { "\($0)" } == c.page, "\(c.alert)")
            #expect(AppTab.day(url) == (try c.day.map(budapestDay)), "\(c.alert) \(c.day ?? "")")
        }
        var la = Calendar(identifier: .gregorian)
        la.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        let dated = try cases.compactMap(\.day).map(budapestDay)
        #expect(!dated.isEmpty)
        // the phone's own notifications open the same places
        for c in cases where c.alert != "test" && (c.day != nil || c.tab != "timetable") {
            #expect(Notifier.link(Notifier.Alert(id: c.alert, title: "", lines: [], day: try c.day.map(budapestDay)))?.absoluteString == c.url, "\(c.alert)")
        }
        // the dated links are Budapest days whose midnight is still the day before west of it (Los Angeles), where
        // a phone's own calendar would open the wrong day: the reason days go by the school's zone
        for d in dated { #expect(la.startOfDay(for: d) != d && la.component(.day, from: d) != Calendar.hu.component(.day, from: d)) }
    }

    @Test("links.json goes into the tests only: not into the app or its widget")
    func contractNotShipped() throws {
        #expect(Bundle(for: TestBundle.self).url(forResource: "links", withExtension: "json") != nil)
        #expect(Bundle.main.bundleURL.pathExtension == "app", "hosted by Firka.app")
        #expect(Bundle.main.url(forResource: "links", withExtension: "json") == nil)
        let widget = try #require(Bundle.main.builtInPlugInsURL?.appendingPathComponent("FirkaWidgetExtension.appex"))
        #expect(FileManager.default.fileExists(atPath: widget.path))
        #expect(Bundle(url: widget)?.url(forResource: "links", withExtension: "json") == nil)
    }

    @Test("firka://more/<list> links")
    func listLinks() {
        #expect(AppTab.page(URL(string: "firka://more/messages")!) == .messages)
        #expect(AppTab.page(URL(string: "firka://more/homework")!) == .homework)
        #expect(AppTab.page(URL(string: "firka://more/tests")!) == .tests)
        #expect(AppTab.page(URL(string: "firka://more")!) == nil)
        #expect(AppTab.page(URL(string: "firka://more/settings")!) == nil, "only the lists a notification is about")
        #expect(AppTab.page(URL(string: "firka://grades/messages")!) == nil)
        #expect(AppTab(url: URL(string: "firka://more/messages")!) == .more)
    }

    @Test("firka://grades/recent opens Jegyek on Legutóbbiak")
    func recentGradesLink() {
        #expect(AppTab(url: AppTab.recentGrades) == .grades)
        #expect(AppTab.isRecentGrades(AppTab.recentGrades))
        #expect(!AppTab.isRecentGrades(URL(string: "firka://grades")!))
        #expect(!AppTab.isRecentGrades(URL(string: "firka://more/recent")!))
    }

    @Test("firka://timetable/<day> links")
    func dayLinks() {
        #expect(AppTab.day(URL(string: "firka://timetable/2026-12-02")!) == budapest(2026, 12, 2), "the school's day")
        #expect(AppTab(url: URL(string: "firka://timetable/2026-12-02")!) == .timetable)
        #expect(AppTab.day(URL(string: "firka://timetable")!) == nil)
        #expect(AppTab.day(URL(string: "firka://timetable/holnap")!) == nil)
        #expect(AppTab.day(URL(string: "firka://grades/2026-12-02")!) == nil)
    }

    @Test("a widget or Live Activity tap opens the day it displayed")
    func widgetTimetableLink() {
        let day = budapest(2026, 12, 2)
        #expect(Shared.timetableLink(for: day).absoluteString == "firka://timetable/2026-12-02")
        #expect(AppTab.day(Shared.timetableLink(for: day)) == day)
    }

    @Test("firka://<tab> links")
    func tabs() {
        #expect(AppTab(url: URL(string: "firka://grades")!) == .grades)
        #expect(AppTab(url: URL(string: "firka://timetable")!) == .timetable)
        #expect(AppTab(url: URL(string: "firka://absences")!) == .absences && AppTab(url: AppTab.absences.url) == .absences)
        #expect(AppTab(url: URL(string: "firka://more")!) == .more)
        #expect(AppTab(url: URL(string: "firka://home")!) == .home)
        #expect(AppTab(url: URL(string: "firka://nope")!) == nil)
        #expect(AppTab(url: URL(string: "https://grades")!) == nil)
        #expect(AppTab(url: Shared.timetableLink) == .timetable, "a tap on the widget or the Live Activity")
    }

    @Test("a link to one message, test or homework opens at least its list")
    func itemLinks() {
        #expect(AppTab.page(URL(string: "firka://more/messages/p7")!) == .messages)
        #expect(AppTab.page(URL(string: "firka://more/tests/t3")!) == .tests)
    }

    @Test("a link to one message, test or homework names it; a list link doesn't")
    func itemIDs() {
        #expect(AppTab.item(URL(string: "firka://more/messages/p7")!) == "p7")
        #expect(AppTab.item(URL(string: "firka://more/tests")!) == nil && AppTab.item(URL(string: "firka://more/personalization/x")!) == nil)
    }
}
