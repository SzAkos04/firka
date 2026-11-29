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
    @Suite("Server notifications: talking to the server", .serialized)
    final class ServerPushNetwork {
        let base = URL(string: "https://push.test:8446")!
        deinit { Stub.stop() }

        @Test("phone on B, server on A: the refused save brings B's own notifications back (B's new grade is announced); the server confirming B quiets them again, so none comes twice")
        func otherAccountOnTheServer() async throws {
            let saved = Token.load()
            defer { Token.delete(); saved?.save(); UserDefaults.standard.removeObject(forKey: Pref.serverAccount) }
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
