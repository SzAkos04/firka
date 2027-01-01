import Foundation
import Testing
@testable import Firka

extension Global {
    /// The KRÉTA client against a fake server: URLs, headers, errors, token renewal.
    @Suite("KRÉTA client", .serialized)
    final class Network {
        let saved = Token.load()
        init() { Token.delete() }
        deinit { Stub.stop(); Token.delete(); saved?.save() }

        @Test("requests: school host, token, headers, date range")
        func request() async throws {
            Stub.start { _ in .init(body: "[\(gradeJSON("a", 5, 100))]") }
            let c = KretaClient(token: testToken())
            let g: [Ertekeles] = try await c.list("Ertekelesek", from: budapest(2026, 11, 2), to: budapest(2026, 11, 8))
            #expect(g.map(\.uid) == ["a"])
            let r = try #require(Stub.requests.first)
            #expect(r.url?.host == "klik000000001.e-kreta.hu")
            #expect(r.url?.path == "/ellenorzo/v3/sajat/Ertekelesek")
            #expect(r.query == ["datumTol": ["2026-11-02"], "datumIg": ["2026-11-08"]])
            #expect(r.value(forHTTPHeaderField: "authorization") == "Bearer acc1")
            #expect(r.value(forHTTPHeaderField: "apiKey") == Kreta.apiKey)
            #expect(r.value(forHTTPHeaderField: "user-agent") == Kreta.userAgent)
        }

        @Test("a week asks from the day before and keeps its own days")
        func week() async throws {
            let monday = budapest(2026, 11, 23)
            Stub.start { _ in .init(body: "[" + [lessonJSON("sun", start: monday.addingTimeInterval(-3600)),
                                                  lessonJSON("mon", start: monday.addingTimeInterval(8 * 3600)),
                                                  lessonJSON("next", start: monday.adding(days: 7).addingTimeInterval(8 * 3600))]
                .joined(separator: ",") + "]") }
            let lessons = try await KretaClient(token: testToken()).week(monday)
            #expect(lessons.map(\.uid) == ["mon"])
            #expect(Stub.requests.first?.query == ["datumTol": ["2026-11-22"], "datumIg": ["2026-11-29"]])
        }

        @Test("query parameters are sent as given, also twice (class averages need that)")
        func repeatedQuery() async throws {
            Stub.start { _ in .init() }
            let q = [URLQueryItem(name: "x", value: "1"), URLQueryItem(name: "x", value: "1")]
            let _: [OsztalyAtlag] = try await KretaClient(token: testToken()).list("Ertekelesek/Atlagok/OsztalyAtlagok", query: q)
            #expect(Stub.requests.first?.query == ["x": ["1", "1"]])
        }

        @Test("server errors are errors, with the code in the Hungarian message")
        func serverError() async {
            Stub.start { _ in .init(status: 503, body: "") }
            await #expect { let _: [Ertekeles] = try await KretaClient(token: testToken()).list("Ertekelesek") } throws: {
                guard case KretaError.http(503) = $0 else { return false }
                return $0.localizedDescription.contains("503")
            }
        }

        @Test("a broken response body is an error, not an empty list")
        func garbage() async {
            Stub.start { _ in .init(body: "<html>karbantartás</html>") }
            await #expect(throws: DecodingError.self) { let _: [Ertekeles] = try await KretaClient(token: testToken()).list("Ertekelesek") }
        }

        @Test("without a school code there's no request: log in again")
        func noInstitute() async {
            Stub.start { _ in .init() }
            await #expect(throws: KretaError.reauth) { let _: [Ertekeles] = try await KretaClient(token: testToken(institute: "")).list("Ertekelesek") }
            #expect(Stub.requests.isEmpty)
        }

        @Test("401: renews the token once, retries, and keeps the new token")
        func renewOn401() async throws {
            let old = testToken()
            old.save()
            Stub.start { r in
                if r.url?.path == "/connect/token" { return .init(body: grantJSON(access: "acc2")) }
                return r.value(forHTTPHeaderField: "authorization") == "Bearer acc2" ? .init(body: "[]") : .init(status: 401, body: "")
            }
            let c = KretaClient(token: old)
            let _: [Ertekeles] = try await c.list("Ertekelesek")
            #expect(Stub.paths() == ["/ellenorzo/v3/sajat/Ertekelesek", "/connect/token", "/ellenorzo/v3/sajat/Ertekelesek"])
            let form = try #require(Stub.requests.first { $0.url?.path == "/connect/token" }).form
            #expect(form == ["institute_code": "klik000000001", "refresh_token": "ref1", "grant_type": "refresh_token", "client_id": Kreta.clientId])
            #expect(Token.load()?.accessToken == "acc2" && Token.load()?.refreshToken == "ref2")
            #expect(await c.token.accessToken == "acc2")
        }

        @Test("401 after a renewal too: log in again")
        func still401() async {
            testToken().save()
            Stub.start { r in r.url?.path == "/connect/token" ? .init(body: grantJSON(access: "acc2")) : .init(status: 401, body: "") }
            await #expect(throws: KretaError.reauth) { let _: [Ertekeles] = try await KretaClient(token: testToken()).list("Ertekelesek") }
        }

        @Test("an expired token is renewed before the request")
        func expired() async throws {
            let old = testToken(expiresIn: -10)
            old.save()
            Stub.start { r in r.url?.path == "/connect/token" ? .init(body: grantJSON(access: "acc2")) : .init() }
            let _: [Ertekeles] = try await KretaClient(token: old).list("Ertekelesek")
            #expect(Stub.paths().first == "/connect/token")
            #expect(Stub.requests.last?.value(forHTTPHeaderField: "authorization") == "Bearer acc2")
        }

        @Test("a renewal in flight holds a background task, and the token request times out in 20 s")
        func renewalHoldsBackgroundTask() async throws {
            let old = testToken(expiresIn: -10)
            old.save()
            let gate = Gate()
            Stub.start { r in
                r.url?.path == "/connect/token" ? .init(body: grantJSON(access: "acc2"), until: { gate.isOpen }) : .init()
            }
            async let renewed = TokenRefresher.shared.fresh(old, force: false)
            try await Stub.waitForRequest { $0.url?.path == "/connect/token" }
            #expect(await Renewal.held == 1)
            #expect(Stub.requests.first { $0.url?.path == "/connect/token" }?.timeoutInterval == 20)
            gate.release()
            #expect(try await renewed.accessToken == "acc2")
            #expect(await Renewal.held == 0)
            #expect(Token.load()?.accessToken == "acc2")
        }

        @Test("a refused renewal releases its background task")
        func refusedRenewalReleases() async {
            let old = testToken(expiresIn: -10)
            old.save()
            Stub.start { r in r.url?.path == "/connect/token" ? .init(status: 400, body: #"{"error":"invalid_grant"}"#) : .init() }
            await #expect(throws: KretaError.reauth) { try await TokenRefresher.shared.fresh(old, force: false) }
            #expect(await Renewal.held == 0)
        }

        @Test("a rejected refresh token (400) means log in again")
        func refreshRejected() async {
            let old = testToken(expiresIn: -10)
            old.save()
            Stub.start { r in r.url?.path == "/connect/token" ? .init(status: 400, body: #"{"error":"invalid_grant"}"#) : .init() }
            await #expect(throws: KretaError.reauth) { let _: [Ertekeles] = try await KretaClient(token: old).list("Ertekelesek") }
        }

        @Test("parallel expired requests renew once")
        func singleRenewal() async throws {
            let old = testToken(expiresIn: -10)
            old.save()
            Stub.start { r in r.url?.path == "/connect/token" ? .init(body: grantJSON(access: "acc2")) : .init() }
            let a = KretaClient(token: old), b = KretaClient(token: old)
            async let x: [Ertekeles] = a.list("Ertekelesek")
            async let y: [Ertekeles] = b.list("Mulasztasok")
            async let z: [Ertekeles] = a.list("HaziFeladatok")
            _ = try await (x, y, z)
            #expect(Stub.paths().filter { $0 == "/connect/token" }.count == 1)
        }

        @Test("two 401s on one token renew once")
        func late401() async throws {
            testToken().save()
            let retried: @Sendable () -> Bool = { Stub.requests.contains { $0.url?.path.hasSuffix("Ertekelesek") == true && $0.value(forHTTPHeaderField: "authorization") == "Bearer acc2" } }
            Stub.start { r in
                if r.url?.path == "/connect/token" { return .init(body: grantJSON(access: "acc2")) }
                if r.value(forHTTPHeaderField: "authorization") != "Bearer acc1" { return .init(body: "[]") }
                // this 401 comes back only after the other request has renewed and retried
                return .init(status: 401, body: "", until: r.url!.path.hasSuffix("Mulasztasok") ? retried : nil)
            }
            let c = KretaClient(token: testToken())
            async let x: [Ertekeles] = c.list("Ertekelesek")
            async let y: [Ertekeles] = c.list("Mulasztasok")
            _ = try await (x, y)
            #expect(Stub.paths().filter { $0 == "/connect/token" }.count == 1)
        }

        @Test("a token renewed elsewhere is reused")
        func renewedElsewhere() async throws {
            testToken(access: "fromBackground", refresh: "ref9").save()
            Stub.start { _ in .init() }
            let _: [Ertekeles] = try await KretaClient(token: testToken(expiresIn: -10)).list("Ertekelesek")
            #expect(Stub.paths() == ["/ellenorzo/v3/sajat/Ertekelesek"])
            #expect(Stub.requests.first?.value(forHTTPHeaderField: "authorization") == "Bearer fromBackground")
        }

        @Test("a completely unreadable list is not a successful empty result")
        func unreadableLists() async {
            Stub.start { _ in .init(body: "[{}]") }
            let client = KretaClient(token: testToken())
            await #expect(throws: KretaError.badAnswer) { let _: [Ertekeles] = try await client.list("Ertekelesek") }
            await #expect(throws: KretaError.badAnswer) { let _: [PostaladaElem] = try await client.list(fullURL: "https://eugyintezes.e-kreta.hu/api/v1/kommunikacio/postaladaelemek/sajat") }
        }

        @Test("a re-login during an old renewal keeps the new token")
        func renewalAfterSameUserRelogin() async throws {
            let gate = Gate()
            Stub.start { r in r.url?.path == "/connect/token" ? .init(body: grantJSON(access: "oldRenewed"), until: { gate.isOpen }) : .init() }
            var token = testToken(access: "a1", refresh: "r1", expiresIn: -10); token.loginID = UUID()
            token.save()
            let old = token  // a constant for the request below: nothing else changes it meanwhile
            async let x: [Ertekeles] = KretaClient(token: old).list("Ertekelesek")
            try await Stub.waitForRequest { $0.url?.path == "/connect/token" }
            var again = testToken(access: "fresh", refresh: "r2"); again.loginID = old.loginID  // same user, new login
            again.save()
            gate.release()
            _ = try? await x
            #expect(Token.load()?.accessToken == "fresh" && Token.load()?.refreshToken == "r2")
        }

        @Test("a failed renewal write keeps the durable KRÉTA token")
        func renewalStorageFailure() async {
            let old = testToken(expiresIn: -10)
            old.save()
            TestFault.keychainWrites = true
            defer { TestFault.keychainWrites = false }
            Stub.start { _ in .init(body: grantJSON(access: "fresh")) }
            await #expect(throws: KretaError.storage) { let _: [Ertekeles] = try await KretaClient(token: old).list("Ertekelesek") }
            #expect(Token.load()?.accessToken == old.accessToken)
        }

        @Test("an empty renewed token keeps the old one")
        func emptyRenewedToken() async {
            Stub.start { r in r.url?.path == "/connect/token" ? .init(body: grantJSON(access: "")) : .init() }
            let old = testToken(expiresIn: -10)
            old.save()
            await #expect(throws: KretaError.badAnswer) { let _: [Ertekeles] = try await KretaClient(token: old).list("Ertekelesek") }
            #expect(Token.load()?.accessToken == old.accessToken)
        }

        @Test("renewals of different accounts aren't shared")
        func renewalsOfTwoAccounts() async throws {
            let gate = Gate()
            Stub.start { r in
                guard r.url?.path == "/connect/token" else { return .init() }
                let body = String(decoding: r.httpBody ?? Data(), as: UTF8.self)
                return body.contains("refA") ? .init(body: grantJSON(access: "accA2"), until: { gate.isOpen }) : .init(body: grantJSON(access: "accB2"))
            }
            let a = testToken(access: "accA", refresh: "refA", expiresIn: -10, user: "diak")
            let b = testToken(access: "accB", refresh: "refB", expiresIn: -10, user: "masik")
            a.save()
            async let x: [Ertekeles] = KretaClient(token: a).list("Ertekelesek")
            try await Stub.waitForRequest { $0.url?.path == "/connect/token" }
            b.save()  // B logged in meanwhile
            let _: [Ertekeles] = try await KretaClient(token: b).list("Ertekelesek")
            #expect(Token.load()?.accessToken == "accB2", "B's own renewal, not A's")
            gate.release()
            _ = try? await x
            #expect(Token.load()?.accessToken == "accB2" && Token.load()?.username == "masik", "A's late token isn't saved over B's")
        }

        @Test("a renewal after logout isn't saved")
        func logoutDuringRenewal() async {
            Stub.start { r in
                if r.url?.path == "/connect/token" { Token.delete(); return .init(body: grantJSON(access: "acc2")) }
                return .init()
            }
            testToken(expiresIn: -10).save()
            await #expect(throws: KretaError.reauth) { let _: [Ertekeles] = try await KretaClient(token: testToken(expiresIn: -10)).list("Ertekelesek") }
            #expect(Token.load() == nil)
        }

        @Test("login: code exchange with PKCE, school and user from the id token")
        func login() async throws {
            Stub.start { _ in .init(body: grantJSON(access: "a", refresh: "r", idToken: jwt(institute: "klik123", user: "kisdiak"), expiresIn: 1800)) }
            let t = try await Kreta.exchange(code: "c0de", verifier: "v3r")
            let form = try #require(Stub.requests.first).form
            #expect(form["code"] == "c0de" && form["code_verifier"] == "v3r" && form["grant_type"] == "authorization_code")
            #expect(form["redirect_uri"] == "https://mobil.e-kreta.hu/ellenorzo-student/prod/oauthredirect" && form["client_id"] == Kreta.clientId)
            #expect(Stub.requests.first?.url?.absoluteString == "https://idp.e-kreta.hu/connect/token")
            #expect(t.iss == "klik123" && t.username == "kisdiak" && t.accessToken == "a" && t.refreshToken == "r")
            #expect(abs(t.expiry.timeIntervalSinceNow - 1740) < 5, "a minute early, to be safe")
        }

        @Test("a refresh without new id/refresh token keeps the old ones")
        func refreshKeepsOld() async throws {
            Stub.start { _ in .init(body: grantJSON(access: "new", refresh: nil)) }
            let t = try await Kreta.refresh(testToken(institute: "klik7", user: "u7"))
            #expect(t.accessToken == "new" && t.refreshToken == "ref1" && t.iss == "klik7" && t.username == "u7")
        }

        @Test("full URLs use the token; a bad URL sends nothing")
        func fullURL() async throws {
            Stub.start { _ in .init(body: "[\(inboxJSON(1))]") }
            let c = KretaClient(token: testToken())
            let m: [PostaladaElem] = try await c.list(fullURL: "https://eugyintezes.e-kreta.hu/api/v1/kommunikacio/postaladaelemek/sajat")
            #expect(m.map(\.azonosito) == [1])
            #expect(Stub.requests.first?.value(forHTTPHeaderField: "authorization") == "Bearer acc1")
            let none: [PostaladaElem] = try await c.list(fullURL: "")
            #expect(none.isEmpty && Stub.requests.count == 1)
        }

        @Test("the keychain keeps exactly one token")
        func keychain() {
            #expect(Token.load() == nil)
            testToken(access: "x").save()
            testToken(access: "y").save()
            #expect(Token.load()?.accessToken == "y")
            Token.delete()
            #expect(Token.load() == nil)
        }

        @Test("saving a token replaces it in place")
        func keychainNoGap() async {
            testToken(access: "a").save()
            let reader = Task.detached {
                var missing = 0
                for _ in 0..<2000 where Token.load() == nil { missing += 1 }
                return missing
            }
            for i in 0..<300 { testToken(access: "t\(i)").save() }
            #expect(await reader.value == 0)
            #expect(Token.load()?.accessToken == "t299")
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

        @Test("the class averages of several education tasks are asked for together, not one after the other")
        func classAveragesTogether() async {
            let both = Gate(), asked = Counter()
            Stub.start { r in
                if r.url!.path.hasSuffix("OsztalyCsoportok") {
                    return .init(body: #"[{"OktatasNevelesiFeladat":{"Uid":"1,F"}},{"OktatasNevelesiFeladat":{"Uid":"2,F"}}]"#)
                }
                if asked.next() == 1 { both.release() }
                return .init(body: #"[{"Tantargy":\#(subjectJSON),"OsztalyCsoportAtlag":\#(both.isOpen ? 4 : 1)}]"#, until: { both.isOpen })
            }
            defer { Stub.stop() }
            let started = Date()
            _ = await Snapshot.classAverages(KretaClient(token: testToken()))
            #expect(both.isOpen && Date().timeIntervalSince(started) < 2, "the first one's answer came only once the second was asked")
        }

        @Test("one education task's averages failing leaves them all as they were")
        func classAveragesOneFails() async {
            Stub.start { r in
                if r.url!.path.hasSuffix("OsztalyCsoportok") {
                    return .init(body: #"[{"OktatasNevelesiFeladat":{"Uid":"1,F"}},{"OktatasNevelesiFeladat":{"Uid":"2,F"}}]"#)
                }
                return r.query["oktatasiNevelesiFeladatUid"]?.first == "2" ? .init(status: 500, body: "") : .init(body: #"[{"Tantargy":\#(subjectJSON),"OsztalyCsoportAtlag":4}]"#)
            }
            defer { Stub.stop() }
            #expect(await Snapshot.classAverages(KretaClient(token: testToken())) == nil)
        }

        @Test("AUD-031 a subject two education tasks average: always the same one's, not whichever a Set gives last")
        func classAveragesOfSeveralTasks() async {
            Stub.start { r in
                if r.url!.path.hasSuffix("OsztalyCsoportok") {
                    return .init(body: "[" + (11...22).map { #"{"OktatasNevelesiFeladat":{"Uid":"\#($0),F"},"IsAktiv":true}"# }.joined(separator: ",") + "]")
                }
                let task = Double(r.query["oktatasiNevelesiFeladatUid"]?.first ?? "") ?? 0
                return .init(body: #"[{"Tantargy":\#(subjectJSON),"OsztalyCsoportAtlag":\#(task / 10)}]"#)
            }
            defer { Stub.stop() }
            let averages = await Snapshot.classAverages(KretaClient(token: testToken()))
            #expect(averages.map { Array($0.values) } == [1.1], "\(String(describing: averages))")
        }
    }
}
