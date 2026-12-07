import Foundation
import Testing
@testable import Firka

extension Global {
    /// Finding a university's Neptun from its web address (NEPTUN_PLAN.md, "Any university"): no login involved.
    @Suite("Neptun: finding a university", .serialized)
    final class NeptunDiscovery {
        deinit { Stub.stop() }

        /// A Neptun web at `path` on uni.neptun.test whose config file says `config`.
        func site(_ path: String = "/hallgatoi/", config: String = #"{"apiServer":{"url": "api/"}}"#, redirect: (from: String, to: String)? = nil) {
            Stub.start { r in
                let p = r.url!.path
                if let redirect, p.hasPrefix(redirect.from) { return .init(status: 301, body: "", location: redirect.to) }
                if p == path || p + "/" == path { return .init(body: "<html><title>Neptun Web</title></html>") }
                if p == path + "assets/config/config.json" { return .init(body: config) }
                return .init(status: 404, body: "")
            }
        }

        @Test("the API is the web address + apiServer.url from the public config file")
        func plain() async throws {
            site()
            let i = try await Institution.discover(web: URL(string: "https://uni.neptun.test/hallgatoi/")!, name: "Teszt Egyetem")
            #expect(i.web.absoluteString == "https://uni.neptun.test/hallgatoi/")
            #expect(i.api.absoluteString == "https://uni.neptun.test/hallgatoi/api/")
            #expect(i.name == "Teszt Egyetem")
        }

        @Test("a config with a BOM, line breaks and extra keys (Óbuda, Debrecen, Szeged write it so)")
        func tolerant() async throws {
            site(config: "\u{FEFF}{\n  \"apiServer\": {\n    \"url\": \"api/\"\n  },\n  \"apmServer\": {\"url\": \"https://x.local:8200\"}\n}")
            let i = try await Institution.discover(web: URL(string: "https://uni.neptun.test/hallgatoi")!, name: "x")
            #expect(i.api.absoluteString == "https://uni.neptun.test/hallgatoi/api/", "a missing trailing slash is added too")
        }

        @Test("a moved address is followed, and the API is taken from where it landed (Pécs: /hallgatoing/ → /hallgato/)")
        func redirect() async throws {
            site("/hallgato/", redirect: (from: "/hallgatoing", to: "/hallgato/"))
            let i = try await Institution.discover(web: URL(string: "https://uni.neptun.test/hallgatoing/")!, name: "x")
            #expect(i.web.absoluteString == "https://uni.neptun.test/hallgato/")
            #expect(i.api.absoluteString == "https://uni.neptun.test/hallgato/api/")
        }

        @Test("a lookup that failed can be tried again with the same typed address")
        func retryAfterFailure() async throws {
            Stub.start { _ in .init(status: 503, body: "") }
            let web = try #require(Institution.address(" uni.neptun.test/hallgatoi/ "))
            await #expect(throws: NeptunError.notNeptun) { try await Institution.discover(web: web, name: "x") }
            site()
            #expect(try await Institution.discover(web: web, name: "x").api.absoluteString == "https://uni.neptun.test/hallgatoi/api/")
        }

        @Test("not a Neptun web: a clear error, before anyone types a password")
        func notNeptun() async throws {
            site(config: "<html>not json</html>")
            await #expect(throws: NeptunError.notNeptun) {
                try await Institution.discover(web: URL(string: "https://uni.neptun.test/hallgatoi/")!, name: "x")
            }
            site()
            await #expect(throws: NeptunError.notNeptun) {
                try await Institution.discover(web: URL(string: "https://uni.neptun.test/rossz/")!, name: "x")
            }
        }

        @Test("the token goes only over HTTPS and only to the university's own site: no plain-HTTP landing, no API elsewhere",
              arguments: [#"{"apiServer":{"url": "https://evil.example/api/"}}"#, #"{"apiServer":{"url": "http://uni.neptun.test/hallgatoi/api/"}}"#])
        func onlyOwnHTTPS(config: String) async throws {
            site(config: config)
            await #expect(throws: NeptunError.notNeptun) {
                try await Institution.discover(web: URL(string: "https://uni.neptun.test/hallgatoi/")!, name: "x")
            }
        }

        @Test("an API on another host of the same university is fine; a redirect to plain HTTP isn't")
        func sameSite() async throws {
            site(config: #"{"apiServer":{"url": "https://api.neptun.test/hallgatoi/api/"}}"#)
            let i = try await Institution.discover(web: URL(string: "https://uni.neptun.test/hallgatoi/")!, name: "x")
            #expect(i.api.host == "api.neptun.test")
            site("/hallgato/", redirect: (from: "/hallgatoing", to: "http://uni.neptun.test/hallgato/"))
            await #expect(throws: (any Error).self) {
                try await Institution.discover(web: URL(string: "https://uni.neptun.test/hallgatoing/")!, name: "x")
            }
        }
    }
}

@Suite("Neptun: the list of universities")
struct InstitutionListTests {
    @Test("the bundled list (scripts/neptun-institutions.mjs) has BME with its checked address")
    func bundled() throws {
        let all = KnownInstitution.all
        #expect(all.count > 20)
        let bme = try #require(all.first { $0.omCode == "FI23344" })
        #expect(bme.name == "Budapesti Műszaki és Gazdaságtudományi Egyetem" && bme.web.absoluteString == "https://neptun.bme.hu/hallgatoi/")
    }

    @Test("search: any part of the name, any case, with or without accents; empty shows all")
    func search() {
        let all = KnownInstitution.all
        #expect(KnownInstitution.search("muszaki", in: all).map(\.omCode) == ["FI23344"])
        #expect(KnownInstitution.search("Szeged", in: all).map(\.name) == ["Szegedi Tudományegyetem"])
        #expect(KnownInstitution.search("  ", in: all).count == all.count)
    }
}

@Suite("University averages: credit-weighted, credit index, corrected credit index")
struct CreditMathTests {
    func g(_ id: String, _ grade: Int?, credit: Double) -> Grade {
        Grade(id: id, date: .now, recorded: .now, subject: Subject(id: id, raw: id), kind: .other, value: .grade, number: grade, credit: credit)
    }

    @Test("passed subjects weigh by their credits; a fail (1) and a subject without a grade don't count in the average")
    func weighted() {
        let term = [g("a", 5, credit: 6), g("b", 3, credit: 4), g("c", 1, credit: 5), g("d", nil, credit: 3)]
        let c = CreditAverages(term)
        #expect(c.taken == 18 && c.completed == 10)
        #expect(c.average == 4.2, "(5·6 + 3·4) / 10")
        #expect(c.creditIndex == 1.4, "(5·6 + 3·4) / 30")
        #expect(abs(c.correctedCreditIndex - 1.4 * 10 / 18) < 1e-9, "credit index × completed / taken credits")
    }

    func t(_ id: String, _ text: String, passed: Bool?, credit: Double?) -> Grade {
        Grade(id: id, date: .now, recorded: .now, subject: Subject(id: id, raw: id), kind: .other, value: .grade, text: text, credit: credit, passed: passed)
    }

    @Test("a passed text result (Aláírva) completes its credits but isn't in the numeric average; Neptun's `passed` beats the number")
    func textAndPassed() {
        let c = CreditAverages([g("a", 5, credit: 6), t("b", "Aláírva", passed: true, credit: 2), t("pe", "Teljesítve", passed: true, credit: 0),
                                t("c", "Nem teljesítette", passed: false, credit: 3)])
        #expect(c.taken == 11 && c.completed == 8 && c.gradedCredits == 6)
        #expect(c.average == 5, "only the numeric grade, over its own credits")
        #expect(c.creditIndex == 1, "5·6 / 30")
        var failedTwo = g("d", 2, credit: 4)
        failedTwo.passed = false
        #expect(CreditAverages([failedTwo]).completed == 0)
    }

    @Test("release check: a 5-credit 4 and a 3-credit text pass: average 4,00 on 5 credits, 8 completed")
    func releaseCreditExample() {
        let c = CreditAverages([g("a", 4, credit: 5), t("b", "Aláírva", passed: true, credit: 3)])
        #expect(c.average == 4 && c.gradedCredits == 5 && c.completed == 8 && c.taken == 8)
    }

    @Test("a course without its credits makes the summary incomplete instead of a confident zero")
    func missingCredit() {
        let c = CreditAverages([Grade(id: "x", date: .now, recorded: .now, subject: Subject(id: "x", raw: "x"), kind: .other, value: .grade, number: 5)])
        #expect(c.incomplete && c.taken == 0)
        #expect(!CreditAverages([g("a", 5, credit: 6)]).incomplete)
    }

    @Test("nothing completed yet: no average, indexes are zero")
    func empty() {
        let c = CreditAverages([g("a", nil, credit: 5)])
        #expect(c.average == nil && c.creditIndex == 0 && c.correctedCreditIndex == 0 && c.taken == 5 && c.completed == 0)
        #expect(CreditAverages([]).correctedCreditIndex == 0)
    }
}

/// A JWT whose payload says when it expires (Neptun's access token; NeptunClient reads `exp`).
func neptunJWT(_ access: String, expires: Date) -> String {
    let payload = Data(#"{"sub":"\#(access)","exp":\#(Int(expires.timeIntervalSince1970))}"#.utf8).base64EncodedString()
        .replacingOccurrences(of: "=", with: "").replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
    return "eyJhbGciOiJIUzI1NiJ9.\(payload).sig"
}

extension Global {
    /// The Neptun client against a fake Neptun. Shapes from BME's web client and the references (NEPTUN_PLAN.md
    /// sections 2–3); the response bodies are NOT verified at BME yet.
    @Suite("Neptun: the client", .serialized)
    final class NeptunClientTests {
        let uni = Institution(name: "Teszt", web: URL(string: "https://uni.neptun.test/hallgatoi/")!,
                              api: URL(string: "https://uni.neptun.test/hallgatoi/api/")!)
        deinit { Stub.stop() }

        func session(_ access: String = "a1", expiresIn: TimeInterval = 600, cookie: String = "old") -> NeptunSession {
            NeptunSession(institution: uni, accessToken: neptunJWT(access, expires: Date().addingTimeInterval(expiresIn)),
                          cookies: ["rt": cookie])
        }
        func bearer(_ r: URLRequest) -> String? { r.value(forHTTPHeaderField: "authorization") }

        @Test("a request carries the token and the session's cookies, and the answer's `data` is unwrapped")
        func request() async throws {
            Stub.start { _ in .init(body: #"{"data":[{"value":"t1","text":"2026/27/1"}]}"#) }
            let c = NeptunClient(session: session())
            let terms: [NeptunTerm] = try await c.get("TakenSubjects/Terms")
            #expect(terms.map(\.value) == ["t1"])
            let r = try #require(Stub.requests.last)
            #expect(r.url?.absoluteString == "https://uni.neptun.test/hallgatoi/api/TakenSubjects/Terms")
            #expect(bearer(r) == "Bearer " + (await c.session.accessToken))
            #expect(r.value(forHTTPHeaderField: "cookie") == "rt=old")
        }

        @Test("a token about to expire is renewed first (Account/GetNewTokens, empty body, cookies); the new cookie is kept")
        func renewFirst() async throws {
            let fresh = neptunJWT("a2", expires: Date().addingTimeInterval(600))
            Stub.start { r in
                if r.url?.path.hasSuffix("/Account/GetNewTokens") == true {
                    return .init(body: #"{"accessToken":"\#(fresh)"}"#, headers: ["Set-Cookie": "rt=new; Path=/; HttpOnly"])
                }
                return .init(body: #"{"data":[]}"#)
            }
            let c = NeptunClient(session: session(expiresIn: 10))
            let _: [NeptunTerm] = try await c.get("TakenSubjects/Terms")
            let renew = try #require(Stub.requests.first)
            #expect(renew.httpMethod == "POST" && renew.url?.path == "/hallgatoi/api/Account/GetNewTokens")
            #expect(renew.value(forHTTPHeaderField: "cookie") == "rt=old" && String(decoding: renew.httpBody ?? Data(), as: UTF8.self) == "{}")
            #expect(bearer(try #require(Stub.requests.last)) == "Bearer " + fresh)
            #expect(Stub.requests.last?.value(forHTTPHeaderField: "cookie") == "rt=new")
            #expect(await c.session.cookies["rt"] == "new")
            #expect(await c.session.expiry > Date().addingTimeInterval(500))
        }

        @Test("a 401: renewed once and retried; a refused renewal means logging in again")
        func turnedAway() async throws {
            let fresh = neptunJWT("a2", expires: Date().addingTimeInterval(600))
            Stub.start { r in
                if r.url?.path.hasSuffix("/Account/GetNewTokens") == true { return .init(body: #"{"data":{"accessToken":"\#(fresh)"}}"#) }
                return r.value(forHTTPHeaderField: "authorization") == "Bearer " + fresh ? .init(body: #"{"data":[]}"#) : .init(status: 401, body: "")
            }
            let c = NeptunClient(session: session())
            let _: [NeptunTerm] = try await c.get("TakenSubjects/Terms")
            #expect(Stub.paths().filter { $0.hasSuffix("GetNewTokens") }.count == 1)

            Stub.start { _ in .init(status: 401, body: "") }
            await #expect(throws: KretaError.self) { let _: [NeptunTerm] = try await NeptunClient(session: self.session()).get("TakenSubjects/Terms") }
        }

        @Test("a renewal refused (400/401/403) means logging in again; a busy server or an odd answer keeps the session for the next try",
              arguments: [(401, "", true), (403, "", true), (400, "", true), (429, "", false), (503, "", false),
                          (200, #"{"unexpected":1}"#, false), (200, #"{"accessToken":""}"#, false), (200, "<html>", false)])
        func renewalFailures(status: Int, body: String, reauth: Bool) async throws {
            Stub.start { r in r.url?.path.hasSuffix("/Account/GetNewTokens") == true ? .init(status: status, body: body) : .init(body: #"{"data":[]}"#) }
            let old = session(expiresIn: 10)
            let c = NeptunClient(session: old)
            do {
                let _: [NeptunTerm] = try await c.get("TakenSubjects/Terms")
                Issue.record("expected a failure")
            } catch KretaError.reauth {
                #expect(reauth, "\(status) \(body) isn't a refused session")
            } catch {
                #expect(!reauth, "\(status) means logging in again, got \(error)")
            }
            #expect(await c.session == old)
        }

        /// GetNewTokens answers `fresh` once `gate` opens.
        func renewing(to fresh: String, gate: Gate) {
            Stub.start { r in
                if r.url?.path.hasSuffix("/Account/GetNewTokens") == true { return .init(body: #"{"accessToken":"\#(fresh)"}"#, until: { gate.isOpen }) }
                return .init(body: #"{"data":[]}"#)
            }
        }

        @Test("a failed renewal write keeps the durable Neptun session")
        func renewalStorageFailure() async throws {
            let old = session(expiresIn: 10), gate = Gate()
            old.save()
            gate.release()
            renewing(to: neptunJWT("fresh", expires: Date().addingTimeInterval(600)), gate: gate)
            TestFault.keychainWrites = true
            defer { TestFault.keychainWrites = false; NeptunSession.delete() }
            await #expect(throws: KretaError.storage) {
                let _: [NeptunTerm] = try await NeptunProvider(session: old).client.get("TakenSubjects/Terms")
            }
            #expect(NeptunSession.load() == old)
        }

        @Test("the app's and the background task's clients of one session renew it once, and the second uses what the first saved")
        func oneRenewalForTwoClients() async throws {
            defer { NeptunSession.delete() }
            let old = session(expiresIn: 10), fresh = neptunJWT("a2", expires: Date().addingTimeInterval(600))
            old.save()
            let gate = Gate()
            renewing(to: fresh, gate: gate)
            let app = NeptunProvider(session: old).client, background = NeptunProvider(session: old).client
            async let x: [NeptunTerm] = app.get("TakenSubjects/Terms")
            try await Stub.waitForRequest()
            async let y: [NeptunTerm] = background.get("TakenSubjects/Terms")
            gate.release()
            _ = try await (x, y)
            let later = NeptunProvider(session: old).client  // made from the old session, after the renewal
            let _: [NeptunTerm] = try await later.get("TakenSubjects/Terms")
            #expect(Stub.paths().filter { $0.hasSuffix("GetNewTokens") }.count == 1)
            #expect(NeptunSession.load()?.accessToken == fresh)
        }

        @Test("the same student logging in again while an old renewal runs: the new login stays")
        func renewalAfterSameStudentRelogin() async throws {
            defer { NeptunSession.delete() }
            var old = session(expiresIn: 10); old.loginID = UUID()
            old.save()
            let gate = Gate()
            renewing(to: neptunJWT("a2", expires: Date().addingTimeInterval(600)), gate: gate)
            let c = NeptunProvider(session: old).client
            async let x: [NeptunTerm] = c.get("TakenSubjects/Terms")
            try await Stub.waitForRequest()
            var again = session("a9", cookie: "again"); again.loginID = UUID()  // a new login of the same student
            again.save()
            gate.release()
            _ = try? await x
            #expect(NeptunSession.load() == again)
        }

        @Test("logged out while a renewal ran: the renewed session isn't saved back; another student's login isn't overwritten")
        func renewalAfterLogout() async throws {
            defer { NeptunSession.delete() }
            let old = session(expiresIn: 10), fresh = neptunJWT("a2", expires: Date().addingTimeInterval(600))
            old.save()
            var gate = Gate()
            renewing(to: fresh, gate: gate)
            let c = NeptunProvider(session: old).client
            async let x: [NeptunTerm] = c.get("TakenSubjects/Terms")
            try await Stub.waitForRequest()
            NeptunSession.delete()
            gate.release()
            _ = try? await x
            #expect(NeptunSession.load() == nil)

            old.save()
            gate = Gate()
            renewing(to: fresh, gate: gate)
            let c2 = NeptunProvider(session: old).client
            async let y: [NeptunTerm] = c2.get("TakenSubjects/Terms")
            try await Stub.waitForRequest()
            let b = session("b1", cookie: "b")
            b.save()  // B logged in on this phone meanwhile
            gate.release()
            _ = try? await y
            #expect(NeptunSession.load() == b)
        }

        @Test("two requests turned away with one token: one renewal and one retry each, even when the second 401 comes after the renewal; its stale cookie doesn't roll the new session back")
        func late401() async throws {
            let fresh = neptunJWT("a2", expires: Date().addingTimeInterval(600))
            let retried: @Sendable () -> Bool = {
                Stub.requests.contains { $0.url?.path.hasSuffix("/Terms") == true && $0.value(forHTTPHeaderField: "authorization") == "Bearer " + fresh }
            }
            Stub.start { r in
                if r.url?.path.hasSuffix("/Account/GetNewTokens") == true {
                    return .init(body: #"{"accessToken":"\#(fresh)"}"#, headers: ["Set-Cookie": "rt=new; Path=/"])
                }
                if r.value(forHTTPHeaderField: "authorization") == "Bearer " + fresh { return .init(body: #"{"data":[]}"#) }
                // the old token's 401 for this one comes back only after the other request has renewed and retried
                if r.url?.path.hasSuffix("/TakenSubjects") == true {
                    return .init(status: 401, body: "", until: retried, headers: ["Set-Cookie": "rt=stale; Path=/"])
                }
                return .init(status: 401, body: "")
            }
            let c = NeptunClient(session: session())
            async let x: [NeptunTerm] = c.get("TakenSubjects/Terms")
            async let y: [NeptunTerm] = c.get("TakenSubjects")
            _ = try await (x, y)
            #expect(Stub.paths().filter { $0.hasSuffix("GetNewTokens") }.count == 1)
            #expect(Stub.paths().filter { !$0.hasSuffix("GetNewTokens") }.count == 4, "each request sent at most twice")
            #expect(await c.session.cookies["rt"] == "new")
        }
    }
}

/// A Neptun of the tests' own, with the shapes the references document (UNVERIFIED at BME).
struct FakeNeptun {
    var terms = #"[{"value":"0","text":"0. félév"},{"value":"t2","text":"2026/27/1"},{"value":"t1","text":"2025/26/2"}]"#
    var subjects = #"[{"subjectId":"s1","subjectCode":"BMEVISZAA01","subjectName":"Analízis 1","subjectCredit":6,"termId":"t2"},{"subjectId":"s2","subjectCode":"BMEVIIIAA02","subjectName":"Programozás alapjai","subjectCredit":5,"termId":"t2"},{"subjectId":"s3","subjectCode":"BMETE90AX00","subjectName":"Fizika 1","subjectCredit":4,"termId":"t2"}]"#
    var results = ["s1": #"{"resultValue":4,"resultName":"Jó","passed":true}"#, "s2": #"{"resultValue":1,"resultName":"Elégtelen","passed":false}"#]
    var messages = #"[{"messageId":"1","subject":"Vizsgajelentkezés","sendDate":"2026-12-01T10:00:00","isNew":true,"senderUserId":"u9"}]"#
    /// This week's Tuesday 8:15–10:00, whatever the week (Neptun's local time, no zone).
    var calendar: String = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = Calendar.hu.timeZone
        f.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
        let tue = Date().startOfWeek.adding(days: 1)
        let start = f.string(from: tue.addingTimeInterval(8 * 3600 + 15 * 60)), end = f.string(from: tue.addingTimeInterval(10 * 3600))
        return #"[{"classInstanceId":"c1","title":"Analízis 1 (EA)","start":"\#(start)","end":"\#(end)","location":"K.287","courseType":"Elmélet"},{"title":"no times"}]"#
    }()
    var fail: Set<String> = []
    /// The details answer's `data` as is, instead of `{"subjectResult": …}` (an unknown shape).
    var details: String?

    func reply(_ r: URLRequest) -> Stub.Reply {
        let path = r.url!.path.replacingOccurrences(of: "/hallgatoi/api/", with: "")
        let wrap = { (s: String) in Stub.Reply(body: #"{"data":\#(s)}"#) }
        if fail.contains(path) { return .init(status: 500, body: "") }
        switch path {
        case "TakenSubjects/Terms": return wrap(terms)
        case "TakenSubjects":  // the rows of the term asked for, like the real server
            let asked = URLComponents(url: r.url!, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "request.termId" }?.value ?? "t2"
            return wrap(subjects.replacingOccurrences(of: #""termId":"t2""#, with: #""termId":"\#(asked)""#))
        case "SubjectCourse/GetSubjectDetails" where details != nil: return wrap(details!)
        case "SubjectCourse/GetSubjectDetails":
            let id = URLComponents(url: r.url!, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "subjectId" }?.value ?? ""
            return wrap(#"{"subjectResult":\#(results[id] ?? "null")}"#)
        case "Message/GetReceivedMessages": return wrap(messages)
        case "Calendar/GetCalendarEvents": return wrap(calendar)
        default: return .init(status: 404, body: "")
        }
    }
}

extension Global {
    @Suite("Neptun: from its answers to the app's models (shapes UNVERIFIED at BME)", .serialized)
    final class NeptunProviderTests {
        let uni = Institution(name: "Teszt Egyetem", web: URL(string: "https://uni.neptun.test/hallgatoi/")!,
                              api: URL(string: "https://uni.neptun.test/hallgatoi/api/")!)
        deinit { Stub.stop() }

        func provider(_ fake: FakeNeptun = FakeNeptun()) -> NeptunProvider {
            Stub.start(fake.reply)
            return NeptunProvider(session: NeptunSession(institution: uni, accessToken: neptunJWT("a", expires: Date().addingTimeInterval(600)), cookies: [:]))
        }

        @Test("terms listed oldest first still make the newest one current, and the list newest first")
        func ascendingTerms() async throws {
            var fake = FakeNeptun()
            fake.terms = #"[{"value":"0","text":"0. félév"},{"value":"t1","text":"2025/26/2"},{"value":"t2","text":"2026/27/1"}]"#
            let s = try await provider(fake).fetch(old: nil)
            #expect(s.semesters.map(\.id) == ["t2", "t1"] && s.semesters.first?.current == true)
        }

        @Test("an unreadable calendar does not count as a downloaded empty week")
        func malformedCalendar() async throws {
            var fake = FakeNeptun()
            let p = provider(fake)
            let old = try await p.fetch(old: nil)
            fake.calendar = #"[{"unknown":true}]"#
            Stub.start(fake.reply)
            let stale = try await p.fetch(old: old)
            #expect(stale.lessons == old.lessons && stale.syncedWeeks.isEmpty)
            fake.calendar = "[]"
            Stub.start(fake.reply)
            let free = try await p.fetch(old: stale)
            #expect(free.lessons.isEmpty && free.syncedWeeks.count == 2)
        }

        @Test("a result's date is when it first showed up, not when the subject was taken; later syncs keep it")
        func firstSeen() async throws {
            var fake = FakeNeptun()
            fake.results = [:]
            let p = provider(fake)
            let term = NeptunTerm(value: "t2", text: "2026/27/1")
            var october = try await p.courses(term: term, old: nil)
            for i in october.indices { october[i].date = Date().addingTimeInterval(-60 * 86400); october[i].recorded = october[i].date }
            var old = Snapshot()
            old.courses = october
            fake.results = ["s1": #"{"resultValue":5,"resultName":"Jeles","passed":true}"#]
            Stub.start(fake.reply)
            let december = try await p.courses(term: term, old: old)
            let first = try #require(december.first { $0.subject.id == "s1" })
            #expect(first.date > Date().addingTimeInterval(-60), "the first December grade is new now")
            old.courses = december
            let later = try await p.courses(term: term, old: old)
            #expect(later.first { $0.subject.id == "s1" }?.date == first.date)
        }

        @Test("a subject whose details fail keeps its earlier result (no new grade when it comes back); the rest are filled in")
        func detailFails() async throws {
            var fake = FakeNeptun()
            fake.results["s3"] = #"{"resultValue":5,"resultName":"Jeles","passed":true}"#
            let p = provider(fake)
            let term = NeptunTerm(value: "t2", text: "2026/27/1")
            let before = try await p.courses(term: term, old: nil)
            var old = Snapshot()
            old.courses = before
            Stub.start { r in
                if r.url!.query?.contains("subjectId=s3") == true { return .init(status: 503, body: "") }
                return fake.reply(r)
            }
            let after = try await p.courses(term: term, old: old)
            let s3 = try #require(after.first { $0.subject.id == "s3" })
            #expect(s3.number == 5 && s3.date == before.first { $0.subject.id == "s3" }?.date)
            #expect(after.first { $0.subject.id == "s1" }?.number == 4)
        }

        @Test("many subjects: at most 4 detail requests at a time; a cancel stops the sync instead of leaving results out")
        func manyDetails() async throws {
            var fake = FakeNeptun()
            fake.subjects = "[" + (1...20).map { #"{"subjectId":"x\#($0)","subjectName":"Tárgy \#($0)","subjectCredit":2}"# }.joined(separator: ",") + "]"
            let p = provider(fake)
            let gate = Gate()
            Stub.start { r in
                var reply = fake.reply(r)
                if r.url!.path.hasSuffix("GetSubjectDetails") { reply.until = { gate.isOpen } }
                return reply
            }
            let details = { Stub.requests.filter { $0.url!.path.hasSuffix("GetSubjectDetails") }.count }
            let sync = Task { try await p.courses(term: NeptunTerm(value: "t2", text: "x"), old: nil) }
            try await Stub.waitForRequest { $0.url!.path.hasSuffix("GetSubjectDetails") }
            try await Task.sleep(for: .milliseconds(200))  // a 5th would have started by now (no event says "none will")
            #expect(details() == 4)
            sync.cancel()
            gate.release()
            await #expect(throws: CancellationError.self) { try await sync.value }
        }

        @Test("a row of another term never joins the current one; rows all of another term aren't a verified empty term")
        func rowsOfAnotherTerm() async throws {
            func courses(_ rows: [String]) async throws -> [String] {
                var fake = FakeNeptun()
                fake.subjects = "[" + rows.joined(separator: ",") + "]"
                return try await provider(fake).courses(term: NeptunTerm(value: "t2", text: "2026/27/1"), old: nil).map(\.id)
            }
            let own = #"{"subjectId":"s1","subjectName":"Analízis","subjectCredit":6,"termId":"t2"}"#
            let bare = #"{"subjectId":"s2","subjectName":"Prog","subjectCredit":5}"#  // the shape without termId stays readable
            let other = #"{"subjectId":"s3","subjectName":"Régi","subjectCredit":4,"termId":"t1"}"#
            #expect(try await courses([own]) == ["t2/s1"])
            #expect(try await courses([bare]) == ["t2/s2"])
            #expect(try await courses([own, bare, other]) == ["t2/s1", "t2/s2"], "mixed: only this term's")
            await #expect(throws: (any Error).self) { _ = try await courses([other]) }
        }

        @Test("the same subject listed twice is one subject: one details request, its credits counted once; conflicting credits are unknown, in either order")
        func duplicateRows() async throws {
            let row = { (credit: String) in #"{"subjectId":"s1","subjectName":"Analízis","subjectCredit":\#(credit),"termId":"t2"}"# }
            func courses(_ rows: [String]) async throws -> [Grade] {
                var fake = FakeNeptun()
                fake.subjects = "[" + rows.joined(separator: ",") + "]"
                fake.results = ["s1": #"{"resultValue":4,"resultName":"Jó","passed":true}"#]
                return try await provider(fake).courses(term: NeptunTerm(value: "t2", text: "2026/27/1"), old: nil)
            }
            let twice = try await courses([row("2.5"), row("2.5")])
            #expect(Stub.paths().filter { $0.hasSuffix("GetSubjectDetails") }.count == 1)
            let avg = CreditAverages(twice)
            #expect(twice.map(\.id) == ["t2/s1"] && avg.taken == 2.5 && avg.completed == 2.5 && avg.average == 4)
            for order in [[row("2.5"), row("3")], [row("3"), row("2.5")]] {
                let c = try await courses(order)
                #expect(c.count == 1 && c[0].number == 4 && c[0].credit == nil, "which credit is right isn't known")
                #expect(CreditAverages(c).incomplete)
            }
        }

        @Test("a course list of unreadable rows only keeps the last good list of this term, marked as not downloaded")
        func unreadableRowsKeepTheLastGoodTerm() async throws {
            var fake = FakeNeptun()
            let p = provider(fake)
            let good = try await p.fetch(old: nil)
            #expect(good.courses.map(\.id).allSatisfy { $0.hasPrefix("t2/") } && !good.courses.isEmpty)
            fake.subjects = #"[{"subjectId":"s9","subjectName":"B","termId":{"value":"T1"}}]"#
            Stub.start(fake.reply)
            let next = try await p.fetch(old: good)
            #expect(next.courses == good.courses && next.grades == good.grades && next.courseListUnavailable == true)
        }

        @Test("one timetable week failing keeps the other's new lessons and its own old ones, and stays to be downloaded again")
        func oneWeekFails() async throws {
            let monday = Date().startOfWeek, next = monday.adding(days: 7)
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.timeZone = Calendar.hu.timeZone
            f.dateFormat = "yyyy-MM-dd"
            let thisWeek = f.string(from: monday)
            let fake = FakeNeptun()
            let p = provider(fake)
            Stub.start { r in  // next week's calendar fails
                let start = URLComponents(url: r.url!, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "startDate" }?.value
                if let start, !start.hasPrefix(thisWeek) { return .init(status: 503, body: "") }
                return fake.reply(r)
            }
            var old = Snapshot()
            old.lessons = [lesson("old-this", day: monday, from: 600), lesson("old-next", day: next, from: 600)]
            let s = try await p.fetch(old: old)
            #expect(!s.lessons.contains { $0.id == "old-this" } && s.lessons.contains { $0.id == "old-next" } && s.lessons.count == 2)
            #expect(s.syncedWeeks == [monday])
        }

        @Test("the course list failing keeps the old courses and still brings the messages and the timetable")
        func coursesFail() async throws {
            var fake = FakeNeptun()
            let p = provider(fake)
            var old = try await p.fetch(old: nil)
            old.messageList = []
            fake.fail = ["TakenSubjects"]
            Stub.start(fake.reply)
            let s = try await p.fetch(old: old)
            #expect(s.courses == old.courses && !s.courses.isEmpty)
            fake.terms = #"[{"value":"t3","text":"2026/27/2"}]"#
            Stub.start(fake.reply)
            let rollover = try await p.fetch(old: old)
            #expect(rollover.courses.isEmpty && rollover.grades.isEmpty && rollover.courseListUnavailable == true)
            #expect(rollover.semesters.first?.id == "t3")
            #expect(!s.messageList.isEmpty && !s.lessons.isEmpty)
        }

        @Test("semesters (without the 0. félév placeholder), the current one's courses with credits, grades where there is a result")
        func coursesAndGrades() async throws {
            let s = try await provider().fetch(old: nil)
            #expect(s.semesters.map(\.id) == ["t2", "t1"] && s.semesters.first?.current == true)
            #expect(s.courses.map(\.subject.raw) == ["Analízis 1", "Programozás alapjai", "Fizika 1"])
            #expect(s.courses.map(\.credit) == [6, 5, 4])
            #expect(s.grades.map(\.id) == ["t2/s1", "t2/s2"], "Fizika has no result yet")
            #expect(s.grades[0].number == 4 && s.grades[0].text == "Jó" && s.grades[0].credit == 6 && s.grades[0].weight == nil)
            #expect(CreditAverages(s.courses).taken == 15 && CreditAverages(s.courses).completed == 6)
            #expect(s.schoolName == "Teszt Egyetem")
        }

        @Test("a grade keeps the date it was first seen (Neptun gives none), so surprises and the chart stay in order")
        func gradeDates() async throws {
            var old = Snapshot()
            let then = Date(timeIntervalSince1970: 1_700_000_000)  // 2023: before any fetch here
            old.grades = [Grade(id: "t2/s1", date: then, recorded: then, subject: Subject(id: "s1", raw: "Analízis 1"), kind: .other, value: .grade, number: 4)]
            let s = try await provider().fetch(old: old)
            #expect(s.grades.first { $0.id == "t2/s1" }?.date == then)
            #expect(s.grades.first { $0.id == "t2/s2" }!.date > then)
        }

        @Test("messages (source m) and classes from the calendar; an event without times is left out")
        func messagesAndCalendar() async throws {
            let s = try await provider().fetch(old: nil)
            #expect(s.messageList.map(\.id) == ["m1"] && s.messageList[0].title == "Vizsgajelentkezés" && s.messageList[0].unread)
            #expect(s.messageSources == ["m"])
            #expect(s.lessons.map(\.id) == ["c1"], "once, though the fake answers every week with it")
            #expect(s.lessons[0].name == "Analízis 1 (EA)" && s.lessons[0].room == "K.287")
            #expect(s.lessons[0].end.timeIntervalSince(s.lessons[0].start) == 105 * 60)
        }

        @Test("the calendar or the messages failing keep what was there; the terms failing fails the sync")
        func soft() async throws {
            var fake = FakeNeptun()
            fake.fail = ["Calendar/GetCalendarEvents", "Message/GetReceivedMessages"]
            var old = Snapshot()
            old.lessons = [lesson("kept", day: .now, from: 600)]
            old.messageList = [Message(id: "m0", title: "régi", date: .now, html: "")]
            old.messageSources = ["m"]
            let s = try await provider(fake).fetch(old: old)
            #expect(s.lessons.map(\.id) == ["kept"] && s.messageList.map(\.id) == ["m0"])
            fake.fail = ["TakenSubjects/Terms"]
            await #expect(throws: (any Error).self) { try await self.provider(fake).fetch(old: old) }
        }
    }
}

@Suite("University grades: another term's screen")
@MainActor struct TermStateTests {
    let a = Grade(id: "t1/a", date: .now, recorded: .now, subject: Subject(id: "a", raw: "a"), kind: .other, value: .grade, number: 4, credit: 5)

    @Test("what the screen shows: loading, failed with retry, courses, really empty; a failed refresh says the courses shown are the last download's, with retry, also when that was empty")
    func screen() {
        #expect(TermScreen(.loading, stale: false) == TermScreen(loading: true))
        #expect(TermScreen(.failed, stale: false) == TermScreen(problem: "Nem sikerült betölteni ezt a félévet."))
        #expect(TermScreen(.courses([]), stale: false) == TermScreen(empty: "Nincs tárgy ebben a félévben."))
        #expect(TermScreen(.courses([]), stale: true) == TermScreen(empty: "Nincs tárgy ebben a félévben.", problem: TermScreen.staleText),
                "an empty term from the last good download isn't shown as verified now")
        #expect(TermScreen(.courses([a]), stale: true) == TermScreen(courses: [a], problem: TermScreen.staleText))
        #expect(TermScreen(.courses([a]), stale: false) == TermScreen(courses: [a]))
    }

    @Test("each term has its own answers: a late one of t0 isn't t1's; a failed one waits for the retry")
    func ownTerm() async {
        let loads = TermLoads(account: { "x" })
        await loads.load("t0") { [self.a] }
        #expect(loads.screen("t1") == TermScreen(loading: true) && loads.needsLoad("t1"))
        #expect(loads.screen("t0") == TermScreen(courses: [a]) && !loads.needsLoad("t0"))
        await loads.load("t1") { nil }
        #expect(loads.screen("t1") == TermScreen(.failed, stale: false) && !loads.needsLoad("t1"), "the retry button, not a download by itself")
    }

    /// A download held until its gate opens; cancelling its load doesn't end it early (a request already out).
    func held(_ gate: Gate, _ courses: [Grade]?) -> () async -> [Grade]? {
        { await Task.detached { await gate.wait() }.value; return courses }
    }

    /// What the screen's `.task(id: picked)` does each time the term is picked.
    func picked(_ loads: TermLoads, _ fetch: @escaping () async -> [Grade]?) -> Task<Void, Never>? {
        loads.needsLoad("t1") ? Task { await loads.load("t1", fetch) } : nil
    }

    @Test("the term left while its download is out (cancelled), then picked again before that download ends: a new one starts, no stranded spinner")
    func backBeforeTheCancelledOneEnds() async {
        let loads = TermLoads(account: { "x" })
        let ga = Gate(), gb = Gate()
        let first = picked(loads, held(ga, [a]))
        await Task.yield()
        #expect(loads.screen("t1") == TermScreen(loading: true) && !loads.needsLoad("t1"), "A is out")
        first?.cancel()  // left the term: SwiftUI cancels the .task
        let second = picked(loads, held(gb, [a]))  // back again, A still unwinding
        #expect(second != nil, "a cancelled download isn't one to wait for: the term downloads again")
        ga.release()
        await first?.value
        #expect(loads.screen("t1") == TermScreen(loading: true), "B is still out: loading, with a download behind it")
        gb.release()
        await second?.value
        let shown = loads.screen("t1")
        #expect(shown == TermScreen(courses: [a]))
        #expect(CreditAverages(shown.courses).average == 4 && CreditAverages(shown.courses).taken == 5, "the credit summary from B's courses")
        #expect(!loads.needsLoad("t1"))
    }

    @Test("picked again while a live (not cancelled) refresh is out: no second download; the refresh's answer is shown")
    func backWhileALiveOneIsOut() async {
        let loads = TermLoads(account: { "x" })
        let g = Gate()
        let refresh = Task { await loads.load("t1", held(g, [a])) }  // the pull-to-refresh, still running
        await Task.yield()
        #expect(picked(loads, held(Gate(), nil)) == nil, "nothing new: the refresh is coming")
        g.release()
        await refresh.value
        #expect(loads.screen("t1") == TermScreen(courses: [a]))
    }
}

@Suite("Neptun: what isn't downloaded yet says so")
struct NeptunNotYet {
    @Test("no exams from a real Neptun isn't \"Nincs vizsgád\"; the demo's empty list is")
    func exams() {
        #expect(NeptunProvider.examsEmptyText(demo: false) != "Nincs vizsgád")
        #expect(NeptunProvider.examsEmptyText(demo: true) == "Nincs vizsgád")
    }

    @Test("a Neptun message without its text points to Neptun instead of showing nothing")
    func messageText() {
        let m = Message(id: "m1", title: "Vizsga", date: .now, html: "")
        #expect(m.shownHTML.contains("Neptun"))
        #expect(Message(id: "p1", title: "x", date: .now, html: "szia").shownHTML == "szia")
    }
}

@Suite("Messages: the filter fits the account")
struct MessageFilterFit {
    @Test("a university's single source needs no source picker and its menu item is just Üzenetek; KRÉTA keeps its sources")
    func choices() {
        #expect(MessageFilter.choices(university: true).isEmpty)
        #expect(MessageFilter.choices(university: false) == MessageFilter.allCases)
        #expect(MessageFilter.menuTitle(university: true) == "Üzenetek")
        #expect(MessageFilter.menuTitle(university: false) == "Üzenetek, feljegyzések")
    }

    @Test("the account decides the sources, not what loaded: a university whose mailbox never loaded gets no KRÉTA picker; the ones that never loaded are named")
    func sourcesFromTheAccount() {
        #expect(MessageFilter.choices(university: true).isEmpty, "nothing loaded yet, still one mailbox")
        #expect(MessageFilter.unloaded([], university: true) == ["Üzenetek"])
        #expect(MessageFilter.unloaded(["m"], university: true).isEmpty)
        #expect(MessageFilter.unloaded(["p", "f"], university: false) == ["Faliújság"], "the notices never loaded")
        #expect(MessageFilter.unloaded(["p", "n", "f"], university: false).isEmpty)
        #expect(MessageFilter.unloaded([], university: false) == ["Üzenetek", "Faliújság", "Feljegyzések"])
        #expect(MessageFilter.emptyTitle(anyMessages: false, search: "", loaded: false) == "Az üzenetek nem töltődtek be",
                "nothing ever loaded: not \"no messages\"")
        #expect(MessageFilter.emptyTitle(anyMessages: false, search: "") == "Nincs üzenet", "loaded, and empty")
    }

    @Test("the unread badge: the snapshot's effective read state, exact, hidden at zero, with a Hungarian label")
    func unreadBadge() {
        func m(_ id: String, _ unread: Bool) -> Message { Message(id: id, title: "x", date: .now, html: "", unread: unread) }
        var s = Snapshot()
        #expect(s.unreadCount == 0 && MessageFilter.unreadLabel(0) == nil, "none: no badge")
        s.messageList = [m("a", true)]
        #expect(s.unreadCount == 1 && MessageFilter.unreadLabel(1) == "1 olvasatlan üzenet")
        s.messageList += [m("b", true), m("c", true), m("d", false)]
        #expect(s.unreadCount == 3 && MessageFilter.unreadLabel(3) == "3 olvasatlan üzenet")
        s.readMessageIDs = ["a"]
        #expect(s.unreadCount == 2, "opened in the app")
        s.messageBodies = ["b": "<p>Teljes</p>"]
        #expect(s.unreadCount == 1, "its full text downloaded counts as read")
        #expect(MessageFilter.unreadLabel(128) == "128 olvasatlan üzenet", "exact, not 99+")
    }

    @Test("an empty mailbox and a search with no result say different things")
    func emptyStates() {
        #expect(MessageFilter.emptyTitle(anyMessages: false, search: "") == "Nincs üzenet")
        #expect(MessageFilter.emptyTitle(anyMessages: true, search: "zzz") == "Nincs találat")
        #expect(MessageFilter.emptyTitle(anyMessages: true, search: "") == "Ebben nincs üzenet")
    }

    @Test("the line under the title and the filters-on label")
    func filterLabels() {
        #expect(MessageFilter.unreadLine(3) == "3 olvasatlan")
        #expect(MessageFilter.unreadLine(0) == "Mind elolvasva")
        #expect(MessageFilter.summary(read: .all, starred: false, sender: nil) == nil, "nothing on: no label")
        #expect(MessageFilter.summary(read: .unread, starred: false, sender: nil) == "Olvasatlanok")
        #expect(MessageFilter.summary(read: .read, starred: true, sender: "Kovács Anna") == "Olvasottak · Csillagozottak · Kovács Anna")
        #expect(MessageReadFilter.unread.includes(Message(id: "p1", title: "x", date: .now, html: "", unread: true)))
    }

    @Test("combined filters:\"none starred / unread\" only when the whole mailbox has none; else no match")
    func emptyUnderFilters() {
        #expect(MessageFilter.emptyTitle(anyMessages: true, search: "", unreadOnly: true, anyUnread: false, narrowed: true) == "Nincs olvasatlan üzenet")
        #expect(MessageFilter.emptyTitle(anyMessages: true, search: "", unreadOnly: true, anyUnread: true, narrowed: true) == "Nincs találat",
                "an unread one in another source")
        #expect(MessageFilter.emptyTitle(anyMessages: true, search: "", starredOnly: true, anyStarred: false, narrowed: true) == "Nincs csillagozott üzenet")
        #expect(MessageFilter.emptyTitle(anyMessages: true, search: "", starredOnly: true, anyStarred: true, narrowed: true) == "Nincs találat",
                "a starred one from another sender")
        #expect(MessageFilter.emptyTitle(anyMessages: true, search: "", narrowed: true) == "Nincs találat", "read only, or a sender")
        #expect(MessageFilter.emptyTitle(anyMessages: false, search: "", starredOnly: true, anyStarred: false, narrowed: true) == "Nincs üzenet")
    }
}

@Suite("Neptun: the mailbox's first page")
struct NeptunMessagePage {
    func messages(_ n: Int, _ source: String) -> [Message] { (0..<n).map { Message(id: "\(source)\($0)", title: "x", date: .now, html: "") } }

    @Test("a full first page (50) of Neptun messages says older ones aren't shown; fewer, or KRÉTA's, don't")
    func onlyNewest() {
        #expect(NeptunProvider.onlyNewest(messages(50, "m")))
        #expect(!NeptunProvider.onlyNewest(messages(49, "m")))
        #expect(!NeptunProvider.onlyNewest(messages(60, "p")))
    }
}

@Suite("Neptun: a subject's result")
struct NeptunResultDecoding {
    func result(_ json: String) throws -> NeptunSubjectDetails.Result? {
        try JSONDecoder().decode(NeptunSubjectDetails.self, from: Data(json.utf8)).subjectResult
    }

    @Test("a result with something to read is valid: a grade, a failed one, a text only")
    func valid() throws {
        #expect(try result(#"{"subjectResult":{"resultValue":4}}"#)?.resultValue == 4)
        #expect(try result(#"{"subjectResult":{"passed":false}}"#)?.passed == false)
        #expect(try result(#"{"subjectResult":{"resultName":"Aláírva"}}"#)?.resultName == "Aláírva")
        #expect(try result(#"{"subjectResult":{"resultName":"  Aláírva\n"}}"#)?.resultName == "Aláírva", "the edges trimmed")
        #expect(try result(#"{"subjectResult":null}"#) == nil, "explicit null: no result yet")
    }

    @Test("a result object with nothing to read is an unknown answer, not an empty result", arguments: [
        #"{"subjectResult":{}}"#, #"{"subjectResult":{"other":true}}"#, #"{"subjectResult":{"resultName":""}}"#,
        #"{"subjectResult":{"resultName":"   "}}"#, #"{"subjectResult":{"resultName":" \t "}}"#, #"{"subjectResult":{"resultName":"\n\r\n"}}"#,
    ])
    func empty(json: String) {
        #expect(throws: (any Error).self) { try result(json) }
    }
}

@Suite("Neptun: a taken subject's credits")
struct NeptunCreditDecoding {
    func subjects(_ credit: String?) throws -> [NeptunTakenSubject] {
        let field = credit.map { #","subjectCredit":\#($0)"# } ?? ""
        let json = #"[{"subjectId":"s1","subjectName":"Analízis","subjectCredit":6},{"subjectId":"s2","subjectName":"Fizika"\#(field)}]"#
        return try JSONDecoder().decode(NeptunList<NeptunTakenSubject>.self, from: Data(json.utf8)).items
    }

    @Test("an odd credit value doesn't drop the subject (and its grade)", arguments: ["0", "3", "2.5", "null", nil, #""abc""#, "{}"])
    func subjectStays(credit: String?) throws {
        #expect(try subjects(credit).map(\.subjectId) == ["s1", "s2"])
    }

    @Test("the credit read as it is: whole, half, none; a value that isn't a number is unknown", arguments: [
        ("0", 0.0), ("3", 3), ("2.5", 2.5), ("null", nil), (nil, nil), (#""abc""#, nil), ("{}", nil),
    ] as [(String?, Double?)])
    func creditValue(credit: String?, value: Double?) throws {
        #expect(try subjects(credit)[1].subjectCredit == value)
    }

    @Test("a term id present but not a string or a number makes the row unreadable, not one without a term id")
    func unreadableTermId() throws {
        let decode = { (json: String) in try JSONDecoder().decode(NeptunList<NeptunTakenSubject>.self, from: Data(json.utf8)).items.map(\.subjectId) }
        let good = #"{"subjectId":"s1","subjectName":"A","termId":"t2"}"#, bad = #"{"subjectId":"s9","subjectName":"B","termId":{"value":"T1"}}"#
        #expect(try decode("[\(good),\(bad)]") == ["s1"], "mixed: the readable row only")
        #expect(throws: (any Error).self) { try decode("[\(bad)]") }
        #expect(try decode(#"[{"subjectId":"s2","subjectName":"C","termId":null}]"#) == ["s2"], "null is no term id, like a missing one")
    }

    @Test("a negative credit is unknown: the subject stays, the summary says it's incomplete instead of subtracting it")
    func negativeCredit() throws {
        let s = try subjects("-3")
        #expect(s.map(\.subjectId) == ["s1", "s2"] && s[1].subjectCredit == nil)
    }

    @Test("a term id sent as a number is read too")
    func numericTermId() throws {
        let json = #"[{"subjectId":"s1","subjectName":"A","termId":7}]"#
        #expect(try JSONDecoder().decode(NeptunList<NeptunTakenSubject>.self, from: Data(json.utf8)).items.first?.termId == "7")
    }

    @Test("2.5 credits count as 2.5 in the sum and the base; an unknown credit makes the summary incomplete")
    func halfCredits() {
        let g = { (n: Int, c: Double?) in
            Grade(id: "\(n)", date: .now, recorded: .now, subject: Subject(id: "\(n)", raw: "x"), kind: .other, value: .grade, number: n, credit: c)
        }
        let c = CreditAverages([g(4, 2.5), g(5, 3)])
        #expect(c.gradedCredits == 5.5 && c.completed == 5.5 && c.taken == 5.5)
        #expect(abs(c.average! - 25 / 5.5) < 1e-9, "(4·2.5 + 5·3) / 5.5")
        #expect(abs(c.creditIndex - 25 / 30) < 1e-9 && !c.incomplete)
        #expect(CreditAverages([g(4, 2.5), g(5, nil)]).incomplete)
        #expect(2.5.creditText == "2,5" && 3.0.creditText == "3" && 0.0.creditText == "0")
    }

    @Test("a cache saved with whole-number credits still loads")
    func oldCacheCredits() throws {
        let json = #"{"id":"t2/s1","date":"2026-11-01T00:00:00Z","recorded":"2026-11-01T00:00:00Z","subject":{"id":"s1","raw":"A"},"kind":"other","value":"grade","number":4,"credit":5}"#
        let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601
        #expect(try d.decode(Grade.self, from: Data(json.utf8)).credit == 5)
    }
}

@Suite("Neptun: list answers (shapes UNVERIFIED)")
struct NeptunListTests {
    func terms(_ json: String) throws -> [String] { try JSONDecoder().decode(NeptunList<NeptunTerm>.self, from: Data(json.utf8)).items.map(\.value) }
    let t1 = #"{"value":"t1","text":"2026/27/1"}"#

    @Test("a real empty list is empty; an object without a list, or with nothing but other things, is an error, not an empty list")
    func emptyOrUnknown() throws {
        #expect(throws: (any Error).self) { try terms(#"{"items":[{"other":3}],"meta":[]}"#) }
        #expect(try terms("[]").isEmpty)
        #expect(try terms(#"{"items":[]}"#).isEmpty)
        #expect(try terms(#"{"rows":[\#(t1)],"meta":[]}"#) == ["t1"])
        #expect(throws: (any Error).self) { try terms(#"{"meta":[]}"#) }
        #expect(throws: (any Error).self) { try terms("{}") }
        #expect(throws: (any Error).self) { try terms(#"{"total":3}"#) }
    }

    @Test("a metadata array beside the rows doesn't stand for them, whatever the key order")
    func metadataBeside() throws {
        for json in [#"{"meta":[{"page":1}],"items":[\#(t1)]}"#, #"{"items":[\#(t1)],"meta":[{"page":1}]}"#] {
            #expect(try terms(json) == ["t1"])
        }
    }

    @Test("one bad row is skipped; every row bad means the shape changed: an error, so the last good list stays")
    func badRows() throws {
        #expect(try terms(#"[\#(t1),{"value":5}]"#) == ["t1"])
        #expect(throws: (any Error).self) { try terms(#"[{"value":5},{"other":true}]"#) }
    }
}

@Suite("Neptun: taking over the session after logging in on Neptun's page")
struct NeptunLoginTests {
    let uni = Institution(name: "Teszt", web: URL(string: "https://uni.neptun.test/hallgatoi/")!, api: URL(string: "https://uni.neptun.test/hallgatoi/api/")!)

    func cookie(_ name: String, _ value: String, domain: String) -> HTTPCookie {
        HTTPCookie(properties: [.name: name, .value: value, .domain: domain, .path: "/"])!
    }

    @Test("the page's access_token and this university's cookies make the session; other sites' cookies stay out")
    func takeOver() throws {
        let token = neptunJWT("a", expires: Date().addingTimeInterval(600))
        let s = try #require(NeptunLogin.session(storage: ["access_token": token, "translocoLang": "hu"],
                                                 cookies: [cookie("rt", "x", domain: "uni.neptun.test"), cookie("other", "y", domain: "example.com"),
                                                           cookie("lb", "z", domain: ".neptun.test")],
                                                 institution: uni))
        #expect(s.accessToken == token && s.cookies == ["rt": "x", "lb": "z"] && s.institution == uni)
    }

    @Test("not logged in yet (no token on the page): no session")
    func notYet() {
        #expect(NeptunLogin.session(storage: [:], cookies: [], institution: uni) == nil)
        #expect(NeptunLogin.session(storage: ["access_token": ""], cookies: [], institution: uni) == nil)
    }

    @Test("the session is read only on the university's own HTTPS page, not on an SSO page on the way")
    func readOnlyOnOwnPage() {
        #expect(NeptunLogin.canRead(URL(string: "https://uni.neptun.test/hallgatoi/main"), institution: uni))
        #expect(!NeptunLogin.canRead(URL(string: "https://idp.other.test/login"), institution: uni))
        #expect(!NeptunLogin.canRead(URL(string: "http://uni.neptun.test/hallgatoi/main"), institution: uni))
        #expect(!NeptunLogin.canRead(nil, institution: uni))
        #expect(!NeptunLogin.script.contains("Object.entries"), "only the token's key, not the whole storage")
        #expect(NeptunLogin.script.contains("access_token"))
    }

    @Test("cookies of one name: the live, most specific one wins; expired and deleted ones stay out")
    func cookieChoice() throws {
        let token = neptunJWT("a", expires: Date().addingTimeInterval(600))
        func c(_ value: String, domain: String, path: String = "/", expires: Date? = nil) -> HTTPCookie {
            var p: [HTTPCookiePropertyKey: Any] = [.name: "rt", .value: value, .domain: domain, .path: path]
            if let expires { p[.expires] = expires }
            return HTTPCookie(properties: p)!
        }
        let s = try #require(NeptunLogin.session(storage: ["access_token": token], cookies: [
            c("wide", domain: ".neptun.test"), c("own", domain: "uni.neptun.test", path: "/hallgatoi"),
            c("gone", domain: "uni.neptun.test", path: "/hallgatoi/api", expires: Date().addingTimeInterval(-60)),
        ], institution: uni))
        #expect(s.cookies == ["rt": "own"])
        let none = try #require(NeptunLogin.session(storage: ["access_token": token],
                                                    cookies: [c("gone", domain: "uni.neptun.test", expires: .distantPast)], institution: uni))
        #expect(none.cookies.isEmpty)
    }

    @MainActor @Test("a login page closed before the page's session was read hands nothing over; an open one hands it over once")
    func closedPage() {
        let storage = ["access_token": neptunJWT("a", expires: Date().addingTimeInterval(600))]
        var got: [NeptunSession] = []
        let closed = NeptunLoginWebView.Coordinator(institution: uni) { got.append($0) }
        closed.stop()
        closed.deliver(storage: storage, cookies: [])
        #expect(got.isEmpty)
        let open = NeptunLoginWebView.Coordinator(institution: uni) { got.append($0) }
        open.deliver(storage: storage, cookies: [])
        open.deliver(storage: storage, cookies: [])
        #expect(got.count == 1)
    }
}

@Test("Neptun lessons require a positive duration")
func neptunLessonDurations() {
    let start = Date()
    for seconds in [-1.0, 0, 1] {
        let event = NeptunCalendarEvent(start: start, end: start.addingTimeInterval(seconds))
        #expect((Lesson(neptun: event) != nil) == (seconds > 0))
    }
}
