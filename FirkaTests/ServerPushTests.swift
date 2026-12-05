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
        #expect(rules[0] == ["kind": "weekly", "subject": "Matematika", "weekday": 5, "slot": "3"])  // Thursday; 1 = Sunday
        #expect(rules[1] == ["kind": "subject", "subject": "Matematika"])
    }

    @Test("the server is in charge only when there is one, it's switched on, and it confirmed it polls this KRÉTA account")
    func inCharge() {
        let b = ServerPush.Prefs.Account(iss: "klik1", user: "B"), a = ServerPush.Prefs.Account(iss: "klik1", user: "A")
        #expect(ServerPush.isActive(configured: true, switchedOn: true, current: b, confirmed: b))
        #expect(!ServerPush.isActive(configured: true, switchedOn: true, current: b, confirmed: a), "it polls A: B's phone keeps its own")
        #expect(!ServerPush.isActive(configured: true, switchedOn: true, current: b, confirmed: nil), "not confirmed yet")
        #expect(!ServerPush.isActive(configured: true, switchedOn: true, current: nil, confirmed: nil), "a university account")
        #expect(!ServerPush.isActive(configured: false, switchedOn: true, current: b, confirmed: b), "a build without a server")
        #expect(!ServerPush.isActive(configured: true, switchedOn: false, current: b, confirmed: b))
    }

    @Test("the server's status says which account it polls; another one than the phone's is told")
    func statusAccount() throws {
        let st = try JSONDecoder().decode(ServerPush.Status.self, from: Data(#"{"loggedIn":true,"account":{"iss":"klik1","user":"A"}}"#.utf8))
        #expect(st.account == ServerPush.Prefs.Account(iss: "klik1", user: "A"))
        #expect(st.note(current: .init(iss: "klik1", user: "B")) != nil)
        #expect(st.note(current: .init(iss: "klik1", user: "A")) == nil)
    }

    @Test("when the server sends the notifications, the phone sends none")
    func quietWhenTheServerSends() throws {
        var old = Snapshot(), new = Snapshot()
        old.studentName = "Teszt Elek"; new.studentName = "Teszt Elek"; old.updated = budapest(2026, 11, 26)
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

        @Test("phone on B, server on A: the refused save brings B's own notifications back (B's new grade is announced); the server confirming B quiets them again, so none comes twice")
        func otherAccountOnTheServer() async throws {
            let saved = Token.load(), wasOn = UserDefaults.standard.object(forKey: Pref.serverPush)
            defer {
                Token.delete(); saved?.save(); UserDefaults.standard.removeObject(forKey: Pref.serverAccount)
                UserDefaults.standard.set(wasOn, forKey: Pref.serverPush)
            }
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
            #expect(alerts().map(\.title) == ["Új jegy érkezett"], "the phone announces B's grade itself")

            Stub.start { _ in .init(status: 204, body: "") }  // the server logged in to B
            await ServerPush.sync(to: base)
            #expect(alerts().isEmpty, "the server sends it: the phone doesn't, no second one")

            Stub.start { _ in .init(status: 500, body: "") }  // the server down for a while: the last word stands
            await ServerPush.sync(to: base)
            #expect(alerts().isEmpty)
        }

        @Test("settings saves reach the server one at a time, the latest last: an older one can't land after a newer one")
        func savesInOrder() async throws {
            let saved = Token.load(), wasOn = UserDefaults.standard.object(forKey: Pref.serverPush)
            let wasSurprise = UserDefaults.standard.object(forKey: Pref.surpriseGrades)
            defer {
                Token.delete(); saved?.save(); UserDefaults.standard.removeObject(forKey: Pref.serverAccount)
                UserDefaults.standard.set(wasOn, forKey: Pref.serverPush); UserDefaults.standard.set(wasSurprise, forKey: Pref.surpriseGrades)
            }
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
            let bodies = try Stub.requests.map { try JSONDecoder().decode(ServerPush.Prefs.self, from: try #require($0.httpBody)) }
            #expect(bodies.map(\.surprise) == [false, true], "the open one, then only the latest: the server's last write is the latest choice")
            // numbered for the server too, which keeps the newer one if an older save lands late (a slow hop, a restart)
            let client = try #require(UserDefaults.standard.string(forKey: Pref.serverClient))
            #expect(bodies.map(\.client) == [client, client])
            let v = bodies.compactMap(\.version)
            #expect(v.count == 2 && v[1] > v[0] && UserDefaults.standard.integer(forKey: Pref.serverVersion) == v[1], "kept on the phone: a restart counts on")
            #expect(ServerPush.confirmedAccount == ServerPush.Prefs.Account(iss: "klik000000001", user: "B"))
        }

        @Test("another installation is the active one (412): no automatic resend, the server still sends this account's notifications, Settings tells; turning the switch on takes over once")
        func otherInstallation() async throws {
            let saved = Token.load(), wasOn = UserDefaults.standard.object(forKey: Pref.serverPush)
            defer {
                Token.delete(); saved?.save()
                for k in [Pref.serverAccount, Pref.serverTakeover, Pref.serverConflict] { UserDefaults.standard.removeObject(forKey: k) }
                UserDefaults.standard.set(wasOn, forKey: Pref.serverPush)
            }
            testToken(user: "B").save()
            UserDefaults.standard.set(true, forKey: Pref.serverPush)
            ServerPush.toggled(on: false); ServerPush.toggled(on: true); UserDefaults.standard.removeObject(forKey: Pref.serverTakeover)  // on, no takeover pending
            var old = Snapshot(), new = Snapshot()
            old.studentName = "x"; new.studentName = "x"; old.updated = budapest(2026, 11, 26)
            new.grades = try grades(gradeJSON("n1", 4, 100))
            let phoneAnnounces = {
                !Notifier.toPost(old: old, new: new, server: ServerPush.isActive(configured: true, switchedOn: true),
                                 enabled: { _ in true }, surprise: true, isHidden: { _ in false }).isEmpty
            }
            let body = { (r: URLRequest) in try JSONDecoder().decode(ServerPush.Prefs.self, from: try #require(r.httpBody)) }

            Stub.start { _ in .init(status: 412, body: "") }
            await ServerPush.sync(to: base)
            #expect(Stub.requests.count == 1, "not sent again on its own, with or without taking over")
            #expect(try body(Stub.requests[0]).takeover == nil)
            #expect(ServerPush.confirmedAccount == ServerPush.Prefs.Account(iss: "klik000000001", user: "B") && !phoneAnnounces(),
                    "the server polls this account: it sends the notification, the phone doesn't (no double)")
            #expect(ServerPush.conflict != nil, "Settings says another installation's settings apply")

            ServerPush.toggled(on: true)  // the user turns the switch on here: this phone takes over
            let status = { (r: URLRequest) -> Stub.Reply? in r.url?.path == "/api/status" ? .init(body: #"{"loggedIn":true,"generation":0}"#) : nil }
            Stub.start { status($0) ?? .init(status: 400, body: "") }  // a server from before this protocol
            await ServerPush.sync(to: base)
            #expect(UserDefaults.standard.bool(forKey: Pref.serverTakeover), "still to do: kept for the next save")
            Stub.start { status($0) ?? .init(status: 204, body: "") }
            await ServerPush.sync(to: base)
            #expect(try body(Stub.requests.last!).takeover == true && ServerPush.conflict == nil)
            Stub.start { _ in .init(status: 204, body: "") }
            await ServerPush.sync(to: base)
            #expect(try body(Stub.requests[0]).takeover == nil, "taken over once; ordinary saves after it")
        }

        @Test("a takeover is bound to the generation read at switch-on; its answer lost, it's sent again as the same operation (also after a restart); refused because another took over since: it ends, Settings tells, the server still sends")
        func takeoverKeepsItsIdentity() async throws {
            let saved = Token.load(), wasOn = UserDefaults.standard.object(forKey: Pref.serverPush)
            defer {
                Token.delete(); saved?.save()
                for k in [Pref.serverAccount, Pref.serverTakeover, Pref.serverTakeoverBasis, Pref.serverTakeoverVersion, Pref.serverConflict] {
                    UserDefaults.standard.removeObject(forKey: k)
                }
                UserDefaults.standard.set(wasOn, forKey: Pref.serverPush)
            }
            testToken(user: "X").save()
            UserDefaults.standard.set(true, forKey: Pref.serverPush)
            var old = Snapshot(), new = Snapshot()
            old.studentName = "x"; new.studentName = "x"; old.updated = budapest(2026, 11, 26)
            new.grades = try grades(gradeJSON("n1", 4, 100))
            let phoneAnnounces = {
                !Notifier.toPost(old: old, new: new, server: ServerPush.isActive(configured: true, switchedOn: true),
                                 enabled: { _ in true }, surprise: true, isHidden: { _ in false }).isEmpty
            }
            let body = { (r: URLRequest) in try JSONDecoder().decode(ServerPush.Prefs.self, from: try #require(r.httpBody)) }
            let puts = { Stub.requests.filter { $0.httpMethod == "PUT" } }
            var generation = 0
            func serve(put: @escaping (ServerPush.Prefs) -> Stub.Reply) {
                Stub.start { r in
                    if r.url?.path == "/api/status" { return .init(body: #"{"loggedIn":true,"generation":\#(generation)}"#) }
                    return put((try? JSONDecoder().decode(ServerPush.Prefs.self, from: r.httpBody ?? Data()))!)
                }
            }

            ServerPush.toggled(on: true)  // the user's switch-on here, while generation 0 is the server's
            serve { _ in .init(status: 502, body: "") }  // the server took it, the answer was lost on the way
            await ServerPush.sync(to: base)
            let first = try body(try #require(puts().first))
            #expect(first.takeover == true && first.basis == 0)
            #expect(UserDefaults.standard.bool(forKey: Pref.serverTakeover), "still to do")

            generation = 2  // Y took over meanwhile; then X syncs with no new switch-on (the store re-read: a restart)
            serve { p in p.basis == 2 ? .init(status: 204, body: "") : .init(status: 412, body: "") }
            await ServerPush.sync(to: base)
            let again = try body(try #require(puts().first))
            #expect(again.version == first.version && again.basis == 0 && again.takeover == true, "the same operation, not re-decided")
            #expect(!Stub.requests.contains { $0.url?.path == "/api/status" }, "its generation isn't read again")
            #expect(!UserDefaults.standard.bool(forKey: Pref.serverTakeover), "refused: it's over, no retry")
            #expect(ServerPush.conflict != nil && !phoneAnnounces(), "Settings tells; the server sends this account's notifications")

            serve { _ in .init(status: 204, body: "") }
            await ServerPush.sync(to: base)
            #expect(try body(try #require(puts().first)).takeover == nil, "an ordinary save after it, no takeover")

            ServerPush.toggled(on: true)  // the user takes it back deliberately: decided on what the server says now
            serve { p in p.basis == 2 ? .init(status: 204, body: "") : .init(status: 412, body: "") }
            await ServerPush.sync(to: base)
            #expect(try body(try #require(puts().first)).basis == 2 && ServerPush.conflict == nil)
            #expect(!UserDefaults.standard.bool(forKey: Pref.serverTakeover))
        }

        @Test("a takeover held before it ever reached the server, released after another took over: refused, nothing taken back")
        func heldTakeover() async throws {
            let saved = Token.load(), wasOn = UserDefaults.standard.object(forKey: Pref.serverPush)
            defer {
                Token.delete(); saved?.save()
                for k in [Pref.serverAccount, Pref.serverTakeover, Pref.serverTakeoverBasis, Pref.serverTakeoverVersion, Pref.serverConflict] {
                    UserDefaults.standard.removeObject(forKey: k)
                }
                UserDefaults.standard.set(wasOn, forKey: Pref.serverPush)
            }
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

        @Test("off and on again while an old save waits: its 204 (of the earlier on-period) never quiets the phone, before or after the new 409")
        func offOnWithAnOldAnswer() async throws {
            let saved = Token.load(), wasOn = UserDefaults.standard.object(forKey: Pref.serverPush)
            defer {
                Token.delete(); saved?.save(); UserDefaults.standard.removeObject(forKey: Pref.serverAccount)
                UserDefaults.standard.set(wasOn, forKey: Pref.serverPush)
            }
            testToken(user: "B").save()
            UserDefaults.standard.set(true, forKey: Pref.serverPush)
            var old = Snapshot(), new = Snapshot()
            old.studentName = "x"; new.studentName = "x"; old.updated = budapest(2026, 11, 26)
            new.grades = try grades(gradeJSON("n1", 4, 100))
            let phoneAnnounces = {
                !Notifier.toPost(old: old, new: new, server: ServerPush.isActive(configured: true, switchedOn: UserDefaults.standard.bool(forKey: Pref.serverPush)),
                                 enabled: { _ in true }, surprise: true, isHidden: { _ in false }).isEmpty
            }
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

        @Test("a late answer never undoes a newer one: A's old 409 after B's 204, an old 204 after a newer 409, after logout, after the switch went off")
        func lateAnswers() async throws {
            let saved = Token.load(), wasOn = UserDefaults.standard.object(forKey: Pref.serverPush)
            defer {
                Token.delete(); saved?.save(); UserDefaults.standard.removeObject(forKey: Pref.serverAccount)
                UserDefaults.standard.set(wasOn, forKey: Pref.serverPush)
            }
            UserDefaults.standard.set(true, forKey: Pref.serverPush)
            let account = { (u: String) in ServerPush.Prefs.Account(iss: "klik000000001", user: u) }
            var old = Snapshot(), new = Snapshot()
            old.studentName = "x"; new.studentName = "x"; old.updated = budapest(2026, 11, 26)
            new.grades = try grades(gradeJSON("n1", 4, 100))
            let phoneAnnounces = {
                !Notifier.toPost(old: old, new: new, server: ServerPush.isActive(configured: true, switchedOn: UserDefaults.standard.bool(forKey: Pref.serverPush)),
                                 enabled: { _ in true }, surprise: true, isHidden: { _ in false }).isEmpty
            }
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

        @Test("the settings say which KRÉTA account they're for, so the server applies them only to it")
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

        @Test("the status: when it last asked KRÉTA, with what result, and whether it is signed in")
        func status() async throws {
            Stub.start { _ in .init(body: #"{"lastPoll":"2026-11-26T21:39:32.027Z","result":"ok","loggedIn":true}"#) }
            let s = try await ServerPush.status(from: base)
            #expect(s.lastPoll == Kreta.parseDate("2026-11-26T21:39:32.027Z") && s.result == "ok" && s.loggedIn)
            #expect(Stub.paths() == ["/api/status"])

            Stub.start { _ in .init(body: #"{"loggedIn":false}"#) }   // just started, not polled yet
            let fresh = try await ServerPush.status(from: base)
            #expect(fresh.lastPoll == nil && !fresh.loggedIn)
        }

        @Test("confirmed long ago, the server down now (no good poll lately): the phone announces again, so nothing is lost")
        func serverDownPhoneAnnounces() async {
            Stub.start { _ in .init(status: 503, body: "") }
            #expect(await !ServerPush.servesNow(base: base, active: true), "no answer: the phone's own come back")
            #expect(Stub.paths() == ["/api/status"], "one observation, the authenticated one")
            let saved = Token.load()
            defer { Token.delete(); saved?.save() }
            testToken(user: "A").save()
            Stub.start { _ in .init(body: Self.polling("A")) }
            #expect(await ServerPush.servesNow(base: base, active: true), "it polls this account well: the phone stays quiet, no double")
            Stub.start { _ in .init(body: Self.polling("A")) }
            #expect(await !ServerPush.servesNow(base: base, active: false))
            #expect(Stub.requests.isEmpty, "not in charge: not even asked")
        }

        static func polling(_ user: String, healthy: Bool = true) -> String {
            #"{"loggedIn":true,"account":{"iss":"klik000000001","user":"\#(user)"},"generation":0,"healthy":\#(healthy)}"#
        }

        @Test("confirmed on A, the server since signed in to B and polling well: A's phone announces again before its next settings save")
        func healthyServerOnAnotherAccount() async {
            let saved = Token.load()
            defer { Token.delete(); saved?.save() }
            testToken(user: "A").save()
            Stub.start { _ in .init(body: Self.polling("B")) }
            #expect(await !ServerPush.servesNow(base: base, active: true), "its good polls are B's: A's news would be lost")
        }

        @Test("its health and its account come from one answer: a login between two reads can't pair B's good poll with A")
        func oneObservation() async {
            let saved = Token.load()
            defer { Token.delete(); saved?.save() }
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

        @Test("switched off while the takeover's status is being read: no takeover goes, the server keeps its writer")
        func offDuringTakeoverStatus() async throws {
            let saved = Token.load(), wasOn = UserDefaults.standard.object(forKey: Pref.serverPush)
            defer {
                Token.delete(); saved?.save()
                for k in [Pref.serverAccount, Pref.serverTakeover, Pref.serverTakeoverBasis, Pref.serverTakeoverVersion, Pref.serverConflict] {
                    UserDefaults.standard.removeObject(forKey: k)
                }
                UserDefaults.standard.set(wasOn, forKey: Pref.serverPush)
            }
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
    @Test("firka://more/<list> opens that list on the Egyebek tab; firka://more alone stays the tab; an unknown list is just the tab")
    func listLinks() {
        #expect(AppTab.page(URL(string: "firka://more/messages")!) == .messages)
        #expect(AppTab.page(URL(string: "firka://more/homework")!) == .homework)
        #expect(AppTab.page(URL(string: "firka://more/tests")!) == .tests)
        #expect(AppTab.page(URL(string: "firka://more")!) == nil)
        #expect(AppTab.page(URL(string: "firka://more/settings")!) == nil, "only the lists a notification is about")
        #expect(AppTab.page(URL(string: "firka://grades/messages")!) == nil)
        #expect(AppTab(url: URL(string: "firka://more/messages")!) == .more)
    }

    @Test("firka://timetable/<yyyy-MM-dd> opens the timetable on that day (a changed lesson's); anything else, no day")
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

    @Test("firka://<tab> opens that tab (the server's notifications carry one); anything else is ignored")
    func tabs() {
        #expect(AppTab(url: URL(string: "firka://grades")!) == .grades)
        #expect(AppTab(url: URL(string: "firka://timetable")!) == .timetable)
        #expect(AppTab(url: URL(string: "firka://absences")!) == .absences)
        #expect(AppTab(url: URL(string: "firka://more")!) == .more)
        #expect(AppTab(url: URL(string: "firka://home")!) == .home)
        #expect(AppTab(url: URL(string: "firka://nope")!) == nil)
        #expect(AppTab(url: URL(string: "https://grades")!) == nil)
        #expect(AppTab(url: Shared.timetableLink) == .timetable, "a tap on the widget or the Live Activity")
    }
}
