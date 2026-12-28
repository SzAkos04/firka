import Foundation
import Testing
@testable import Firka

/// Fails the POST of a message the way a network does, before anything answers; asked before Stub, which has no such reply.
private final class LostPost: URLProtocol {
    nonisolated(unsafe) static var code: URLError.Code?
    static let posts = Box<Int>(0)
    override class func canInit(with r: URLRequest) -> Bool { code != nil && r.url?.path.hasSuffix("/kommunikacio/uzenetek") == true }
    override class func canonicalRequest(for r: URLRequest) -> URLRequest { r }
    override func stopLoading() {}
    override func startLoading() {
        Self.posts.value += 1
        client?.urlProtocol(self, didFailWithError: URLError(Self.code!))
    }
}

extension Global {
    /// Writing to teachers, against the fake KRÉTA only. The rule: a message goes out once, or never.
    @MainActor @Suite("Writing messages", .serialized)
    final class MessageComposeTests {
        private let saved = SavedAppState()
        private let outbox = Outbox()
        private static let teacherKind = #"{"azonosito":9,"kod":"TANAR","leiras":"Tanár leírás","nev":"Tanár","rovidNev":"T"}"#
        private let anna = Recipient(id: 101, name: "Kovács Anna", kind: CimzettTipus(azonosito: 9, kod: "TANAR", leiras: "Tanár leírás", nev: "Tanár", rovidNev: "T"))

        /// A row of the sent ones' own list: flat and without the text, unlike the inbox's (`inboxJSON`).
        private static let sentRow = #"{"azonosito":9,"uzenetAzonosito":26669244,"uzenetKuldesDatum":"2026-09-01T10:59:00","uzenetFeladoNev":"Nagy László","uzenetFeladoTitulus":"Diák","uzenetTargy":"Fakultáció","hasCsatolmany":false,"isElolvasva":true}"#

        /// The fake KRÉTA with the messaging side; `post` answers the message.
        private func kreta(_ post: @escaping (URLRequest) -> Stub.Reply = { _ in .init(body: "{}") }) -> (URLRequest) -> Stub.Reply {
            { r in
                let p = r.url!.path
                if p.hasSuffix("/kommunikacio/uzenetek") { return post(r) }
                if p.hasSuffix("/adatszotarak/cimzetttipusok") {
                    return .init(body: "[\(Self.teacherKind)," + #"{"azonosito":10,"kod":"IGAZGATOSAG","nev":"Igazgatóság"},{"azonosito":11,"kod":"SZULO"},{"kod":7}]"#)
                }
                if p.hasSuffix("/kreta/alkalmazottak/tanar") {
                    return .init(body: #"[{"kretaAzonosito":102,"nev":"Nagy Péter"},{"kretaAzonosito":"101","nev":"Kovács Anna"},{"nev":"Azonosító nélkül"},{"kretaAzonosito":101,"nev":"Kovács Anna"}]"#)
                }
                if p.hasSuffix("/kreta/alkalmazottak/igazgatosag") { return .init(body: #"[{"kretaAzonosito":103,"nev":"Varga Béla"}]"#) }
                if p.hasSuffix("/postaladaelemek/elkuldott") {
                    return .init(body: "[" + [Self.sentRow, inboxJSON(7, kind: "ELKULDOTT", read: false), inboxJSON(8, kind: "ELKULDOTT", deleted: true), #"{"azonosito":"?"}"#].joined(separator: ",") + "]")
                }
                return FakeKreta().reply(r)
            }
        }
        private var posts: [URLRequest] { Stub.requests.filter { $0.url?.path.hasSuffix("/kommunikacio/uzenetek") == true } }

        /// A signed-in store whose message is written and ready to go.
        private func ready(_ post: @escaping (URLRequest) -> Stub.Reply = { _ in .init(body: "{}") }, token: Token = testToken()) -> AppStore {
            var cache = Snapshot()
            cache.studentName = "Nagy László"
            token.save()
            cache.save(widget: false)
            Stub.start(kreta(post))
            let s = AppStore()
            outbox.edit("", MessageDraft(recipients: [anna], subject: " Hiányzás ", text: "Jó napot!\nHolnap \"nem\" leszek. 🙂\n"), s.data)
            return s
        }

        @Test("the exact message KRÉTA gets, from a student")
        func body() async throws {
            let s = ready()
            #expect(await outbox.send("", s))
            #expect(posts.count == 1)
            let r = try #require(posts.first)
            #expect(r.httpMethod == "POST" && r.url?.absoluteString == "https://eugyintezes.e-kreta.hu/api/v1/kommunikacio/uzenetek")
            let headers = ["content-type": "application/json", "X-Uzenet-Lokalizacio": "hu-HU", "authorization": "Bearer acc1",
                           "apiKey": Kreta.apiKey, "user-agent": Kreta.userAgent, "accept": "*/*"]
            for (k, v) in headers { #expect(r.value(forHTTPHeaderField: k) == v, "\(k)") }
            var json = try #require(try JSONSerialization.jsonObject(with: r.httpBody ?? Data()) as? [String: Any])
            let date = try #require(json.removeValue(forKey: "kuldesDatum") as? String)
            #expect(abs(try #require(ISO8601DateFormatter().date(from: date)).timeIntervalSinceNow) < 60)
            #expect(json.removeValue(forKey: "azonosito") is Int)
            let expected = #"""
            {"cimzettLista":[{"azonosito":101,"kretaAzonosito":101,"nev":"Kovács Anna","tipus":\#(Self.teacherKind)}],"csatolmanyok":[],
             "feladoNev":"Nagy László","feladoTitulus":"Diák","targy":"Hiányzás","szoveg":"Jó napot!\nHolnap \"nem\" leszek. 🙂"}
            """#
            #expect(json as NSDictionary == (try JSONSerialization.jsonObject(with: Data(expected.utf8)) as? NSDictionary))
            #expect(outbox.drafts.isEmpty, "sent: the draft is gone")
        }

        @Test("a parent's account signs as one, by its own name")
        func parent() async throws {
            let claims = Data(#"{"kreta:institute_code":"klik000000001","kreta:user_name":"diak","role":"Gondviselo","name":"Nagy Éva"}"#.utf8).base64URL
            let s = ready(token: testToken(access: "h.\(claims).s"))
            #expect(await outbox.send("", s))
            let json = try #require(try JSONSerialization.jsonObject(with: posts.first?.httpBody ?? Data()) as? [String: Any])
            #expect(json["feladoTitulus"] as? String == "Szülő" && json["feladoNev"] as? String == "Nagy Éva")
        }

        @Test("the school's refusal is said, whatever status it comes with", arguments: [200, 400, 403, 500])
        func refusal(status: Int) async {
            let s = ready { _ in .init(status: status, body: #"{"hibakod":"UzenetKuldesEngedelyRule","uzenet":"Nem"}"#) }
            #expect(await !outbox.send("", s))
            #expect(outbox.entry("", s.data).note == MessageError.notAllowed.errorDescription)
            #expect(outbox.entry("", s.data).draft.subject == " Hiányzás " && posts.count == 1)
        }

        @Test("a timeout or a lost connection: maybe sent, not sent again, the draft stays",
              arguments: [URLError.Code.timedOut, .networkConnectionLost, .badServerResponse])
        func lost(code: URLError.Code) async {
            let s = ready()
            (LostPost.code, LostPost.posts.value) = (code, 0)
            URLProtocol.registerClass(LostPost.self)
            defer { URLProtocol.unregisterClass(LostPost.self); LostPost.code = nil }
            #expect(await !outbox.send("", s))
            let e = outbox.entry("", s.data)
            #expect(e.note == "Lehet, hogy elment. Nézd meg az elküldöttek között, mielőtt újra elküldöd.")
            #expect(e.unsure && !e.sending && e.draft.canSend)
            #expect(LostPost.posts.value == 1)
        }

        @Test("without internet it surely didn't go, and that is said")
        func offline() async {
            let s = ready()
            LostPost.code = .notConnectedToInternet
            URLProtocol.registerClass(LostPost.self)
            defer { URLProtocol.unregisterClass(LostPost.self); LostPost.code = nil }
            #expect(await !outbox.send("", s))
            #expect(outbox.entry("", s.data).note?.hasPrefix("Az üzenet nem ment el.") == true)
        }

        @Test("an answer nobody can read, or a server that broke down on it: maybe sent",
              arguments: [(200, "<html>Karbantartás</html>"), (500, ""), (502, "<html>"), (200, #"{"hibakod":42}"#), (400, #"{"hibakod":{}}"#)])
        func unreadable(status: Int, body: String) async {
            let s = ready { _ in .init(status: status, body: body) }
            #expect(await !outbox.send("", s))
            #expect(outbox.entry("", s.data).unsure && posts.count == 1)
        }

        @Test("led elsewhere, whatever that page answers: maybe sent, and never sent again by itself", arguments: [200, 401, 404])
        func redirected(status: Int) async {
            let s = ready { _ in .init(status: 303, location: "https://eugyintezes.e-kreta.hu/bejelentkezes") }
            let answers = Stub.route
            Stub.route = { r in r.url?.path == "/bejelentkezes" ? .init(status: status, body: "{}") : answers(r) }
            #expect(await !outbox.send("", s))
            #expect(outbox.entry("", s.data).unsure && posts.count == 1)
            // led back to the same address, which then turns the page's request away
            Stub.start(kreta { r in r.httpMethod == "POST" ? .init(status: 303, location: r.url!.absoluteString) : .init(status: status, body: "{}") })
            #expect(await !outbox.send("", s))
            #expect(outbox.entry("", s.data).unsure && posts.count { $0.httpMethod == "POST" } == 1)
        }

        @Test("asked before it goes: to several people, or when it may have gone already")
        func asked() {
            var e = Outbox.Entry(draft: MessageDraft(recipients: [anna], subject: "a", text: "b"))
            #expect(e.question == nil)
            e.note = MessageError.maybeSent.errorDescription
            #expect(e.question == "Lehet, hogy már elment. Elküldöd újra?")
            e.draft.recipients.append(Recipient(id: 102, name: "Nagy Péter", kind: anna.kind))
            #expect(e.question == "Lehet, hogy már elment. Elküldöd újra?")
            e.note = nil
            #expect(e.question == "Elküldöd 2 címzettnek?")
        }

        @Test("a success is one whatever it says", arguments: ["", "[]", "12", #"{"azonosito":5,"hibakod":null}"#, #"{"hibakod":""}"#])
        func success(body: String) async {
            let s = ready { _ in .init(body: body) }
            #expect(await outbox.send("", s))
        }

        @Test("any other error of KRÉTA's: not sent")
        func otherErrors() async {
            let s = ready { _ in .init(status: 400, body: #"{"hibakod":"Valami"}"#) }
            #expect(await !outbox.send("", s))
            #expect(outbox.entry("", s.data).note == MessageError.refused.errorDescription)
            Stub.start(kreta { _ in .init(status: 404, body: "") })
            #expect(await !outbox.send("", s))
            #expect(outbox.entry("", s.data).note?.contains("404") == true)
        }

        @Test("a double tap sends one")
        func doubleTap() async throws {
            let gate = Gate()
            let s = ready { _ in .init(body: "{}", until: { gate.isOpen }) }
            async let first = outbox.send("", s)
            async let second = outbox.send("", s)
            try await Stub.waitForRequest { $0.url?.path.hasSuffix("/kommunikacio/uzenetek") == true }
            #expect(outbox.entry("", s.data).sending)
            outbox.edit("", MessageDraft(), s.data)
            outbox.discard("")
            #expect(outbox.entry("", s.data).draft.canSend, "on its way: neither edited nor thrown away")
            gate.release()
            #expect(await [first, second].count(where: \.self) == 1)
            #expect(posts.count == 1)
        }

        @Test("a 401 is turned away before it's handled: the token is renewed and the message goes once")
        func unauthorized() async {
            let s = ready { r in r.value(forHTTPHeaderField: "authorization") == "Bearer acc2" ? .init(body: "{}") : .init(status: 401, body: "") }
            #expect(await outbox.send("", s))
            #expect(posts.map { $0.value(forHTTPHeaderField: "authorization") } == ["Bearer acc1", "Bearer acc2"], "accepted once")
        }

        @Test("a login that can't be renewed: the draft waits, and the login is asked for")
        func expired() async {
            let s = ready { _ in .init(status: 401, body: "") }
            #expect(await !outbox.send("", s))
            #expect(posts.count == 2 && s.needsReauth && outbox.entry("", s.data).draft.canSend)
        }

        @Test("logging in again as the same student keeps the draft; one on its way meanwhile may have gone; another student's login drops it")
        func sameStudentAgain() async throws {
            let s = ready { _ in .init(status: 401) }, text = "Holnap nem leszek."
            let outbox = Outbox.shared  // the app's own, which the login tells
            outbox.reset()
            defer { outbox.reset() }
            outbox.edit("", MessageDraft(recipients: [anna], subject: "Hiányzás", text: text), s.data)
            #expect(await !outbox.send("", s))
            #expect(await s.signedIn(testToken(access: "uj")))
            #expect(outbox.entry("", s.data).draft.text == text && !outbox.entry("", s.data).sending)

            nonisolated(unsafe) var arrived = false, answer = false
            let route = Stub.route
            Stub.route = { r in
                guard r.httpMethod == "POST", r.url?.path.hasSuffix("/kommunikacio/uzenetek") == true else { return route(r) }
                arrived = true
                return .init(body: "{}", until: { answer })
            }
            let sending = Task { await outbox.send("", s) }
            await until(3) { arrived }
            #expect(await s.signedIn(testToken(access: "uj2")))
            answer = true
            _ = await sending.value
            let e = outbox.entry("", s.data)
            #expect(e.draft.text == text && !e.sending && e.unsure, "nobody saw the answer: the student looks among the sent ones")

            #expect(await s.signedIn(testToken(access: "b", user: "masik")))
            #expect(outbox.drafts.isEmpty)
        }

        @Test("another account while the login is renewed: the message never goes, under neither")
        func switchedWhileRenewing() async throws {
            let gate = Gate()
            let s = ready { _ in .init(status: 401, body: "") }
            let answers = kreta { _ in .init(status: 401, body: "") }
            Stub.start { r in r.url?.path == "/connect/token" ? .init(body: grantJSON(access: "acc2"), until: { gate.isOpen }) : answers(r) }
            async let sent = outbox.send("", s)
            try await Stub.waitForRequest { $0.url?.path == "/connect/token" }
            await s.signedIn(testToken(access: "accB", refresh: "refB", user: "masik"))
            gate.release()
            #expect(await !sent)
            #expect(posts.map { $0.value(forHTTPHeaderField: "authorization") } == ["Bearer acc1"], "only the one turned away")
            #expect(outbox.drafts.isEmpty && outbox.entry("", s.data).draft == MessageDraft(), "the other account sees none of it")
            #expect(!s.needsReauth, "nor its expired login")
        }

        @Test("a logout just as a 401 comes: the message isn't tried again")
        func loggedOutBeforeTheRetry() async throws {
            let c = KretaClient(token: testToken())
            testToken().save()
            let account = Box(true)
            Stub.start(kreta { _ in account.value = false; return .init(status: 401, body: "") })
            await #expect(throws: CancellationError.self) {
                try await c.post(URL(string: "\(Kreta.messaging)/kommunikacio/uzenetek")!, json: Data("{}".utf8)) { account.value }
            }
            #expect(posts.count == 1)
        }

        @Test("a logout while it's on its way: sent once, and nothing of it stays")
        func loggedOutWhileSending() async throws {
            let gate = Gate()
            let s = ready { _ in .init(body: "", until: { gate.isOpen }) }
            async let sent = outbox.send("", s)
            try await Stub.waitForRequest { $0.url?.path.hasSuffix("/kommunikacio/uzenetek") == true }
            s.logout()
            gate.release()
            #expect(await !sent)
            #expect(posts.count == 1 && outbox.drafts.isEmpty && outbox.recipients == nil)
        }

        @Test("who may be written to: teachers and the management, each once, odd rows skipped")
        func recipients() async throws {
            let s = ready()
            try await outbox.loadRecipients(s)
            let all = try #require(outbox.recipients)
            #expect(all.map(\.name) == ["Kovács Anna", "Nagy Péter", "Varga Béla"])
            #expect(all.map(\.id) == [101, 102, 103] && all.map(\.kind.azonosito) == [9, 9, 10])
            #expect(try all.at(0) == anna, "the kind's whole row is kept: it goes back with the message")
            #expect(Recipient.search("péter", in: all).map(\.id) == [102])
        }

        @Test("the management's list failing leaves the teachers; the teachers' failing is an error")
        func recipientsPartly() async throws {
            let s = ready(), answers = kreta()
            Stub.start { r in r.url!.path.hasSuffix("/igazgatosag") ? .init(status: 403, body: "") : answers(r) }
            try await outbox.loadRecipients(s)
            #expect(outbox.recipients?.count == 2)
            Stub.start { r in r.url!.path.hasSuffix("/alkalmazottak/tanar") ? .init(status: 500, body: "") : answers(r) }
            await #expect(throws: KretaError.http(500)) { try await outbox.loadRecipients(s) }
        }

        @Test("the teachers and the management are asked for together")
        func recipientsTogether() async throws {
            let s = ready(), answers = kreta(), second = Gate(), asked = Counter()
            Stub.start { r in
                var reply = answers(r)
                if r.url!.path.contains("/alkalmazottak/") {
                    if asked.next() == 1 { second.release() }
                    reply.until = { second.isOpen }
                }
                return reply
            }
            let started = Date()
            try await outbox.loadRecipients(s)
            #expect(second.isOpen && Date().timeIntervalSince(started) < 2, "the first answer came only once the second was asked")
            #expect(outbox.recipients?.first?.kind.kod == "TANAR", "the teachers first")
        }

        @Test("the sent ones, newest first, without the deleted and the unreadable")
        func sent() async throws {
            let s = ready()
            let list = try await #require(Outbox.school(s)).sentMessages()
            #expect(list.map(\.id) == ["p7", "p9"] && list.allSatisfy { !$0.unread })
            #expect(list.last?.title == "Fakultáció" && list.last?.date == budapest(2026, 9, 1, 10, 59), "a flat row")
            // its text not downloaded: nothing of it is on screen, unlike an inbox message's start
            #expect(list.last?.failedNote == "Nem sikerült letölteni az üzenet szövegét." && list.first?.failedNote.contains("csak az eleje látható") == true)
            // the only one, as on the owner's phone: with it unreadable the whole list failed
            let alone = try Kreta.apiDecoder.decode([Lossy<PostaladaElem>].self, from: Data("[\(Self.sentRow)]".utf8))
            #expect(try Lossy.values(in: alone).map(\.id) == ["p9"])
        }

        @Test("a reply finds its sender by name, never one of two of the same name")
        func reply() async throws {
            var fake = Snapshot()
            fake.messageList = [Message(id: "p1", title: "Kirándulás", author: "nagy péter", authorRole: "osztályfőnök", date: Date(), html: ""),
                                Message(id: "p2", title: "RE: Dolgozat", author: "Ismeretlen Irén", date: Date(), html: "")]
            let s = ready()
            s.data.messageList = fake.messageList
            #expect(outbox.entry("p1", s.data).draft == MessageDraft(subject: "Re: Kirándulás"))
            var typed = outbox.entry("p1", s.data).draft
            typed.text = "Igen"
            outbox.edit("p1", typed, s.data)
            try await outbox.loadRecipients(s)
            #expect(outbox.entry("p1", s.data).draft.recipients.map(\.id) == [102] && outbox.entry("p1", s.data).draft.text == "Igen")
            #expect(outbox.entry("p2", s.data).draft == MessageDraft(subject: "RE: Dolgozat"))
            #expect(outbox.drafts.map(\.id) == ["", "p1"], "the new message's draft is another one")
            // only the subject or the recipient changed: kept, so it's listed too; put back, it's no draft
            let start = outbox.entry("p2", s.data).draft
            var changed = start
            changed.subject = "Re: Bocsánat"
            outbox.edit("p2", changed, s.data)
            #expect(outbox.drafts.map(\.id) == ["", "p1", "p2"])
            outbox.edit("p2", start, s.data)
            changed = start
            changed.toggle(anna)
            #expect(outbox.drafts.map(\.id) == ["", "p1"])
            outbox.edit("p2", changed, s.data)
            #expect(outbox.drafts.map(\.id) == ["", "p1", "p2"])
            outbox.discard("p2")
            outbox.discard("p1")
            #expect(outbox.drafts.map(\.id) == [""])
            let twins = [anna, Recipient(id: 200, name: "Kovács Anna", kind: anna.kind)]
            #expect(Recipient.named("Kovács Anna", in: twins) == nil)
        }

        @Test("not ready without a recipient, a subject or a text: nothing goes")
        func incomplete() async {
            let s = ready()
            for d in [MessageDraft(subject: "a", text: "b"), MessageDraft(recipients: [anna], subject: " ", text: "b"), MessageDraft(recipients: [anna], subject: "a", text: "\n")] {
                outbox.edit("", d, s.data)
                #expect(await !outbox.send("", s))
            }
            #expect(posts.isEmpty)
        }

        @Test("a university has none of it")
        func university() async {
            let s = ready()
            s.data.university = true
            #expect(Outbox.school(s) == nil)
            #expect(await !outbox.send("", s))
            await #expect(throws: MessageError.self) { try await NeptunProvider(session: neptunSession()).send(MessageDraft(), from: "", account: nil) }
            #expect(posts.isEmpty)
        }

        @Test("a typed text's lines show in Elküldött")
        func lines() {
            #expect("Jó napot!\n3 < 5".lineBreaksAsHTML == "Jó napot!<br>3 < 5")
            #expect("<p>a</p>\n<p>b</p>".lineBreaksAsHTML == "<p>a</p>\n<p>b</p>")
        }
    }
}
