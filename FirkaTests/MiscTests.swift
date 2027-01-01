import CryptoKit
import Foundation
import SwiftUI
import Testing
import UIKit
@testable import Firka

@Suite("Login, text, small helpers")
struct MiscTests {
    @Test("PKCE: S256 challenge of a 43-character verifier, both in the login URL")
    func pkce() {
        let p = PKCE()
        #expect(p.verifier.count == 43 && p.state.count == 22)
        #expect(p.challenge == Data(SHA256.hash(data: Data(p.verifier.utf8))).base64URL)
        let url = p.loginURL.absoluteString
        #expect(url.hasPrefix("https://idp.e-kreta.hu/Account/Login") && url.contains(p.challenge) && url.contains(Kreta.clientId))
        #expect(PKCE().verifier != p.verifier)
    }

    @Test("JWT claims, any base64 padding; garbage gives nothing")
    func jwt() {
        for claims in [#"{"kreta:institute_code":"klik000"}"#, #"{"kreta:institute_code":"klik0001"}"#, #"{"kreta:institute_code":"klik00012"}"#] {
            let token = "h." + Data(claims.utf8).base64URL + ".s"
            #expect((Kreta.jwtPayload(token)["kreta:institute_code"] as? String)?.hasPrefix("klik") == true)
        }
        #expect(Kreta.jwtPayload("nem-jwt").isEmpty && Kreta.jwtPayload("a.!!!.b").isEmpty)
    }

    @Test("HTML previews", arguments: [
        ("<p>Kedves Diákok!</p><p>Holnap</p>", "Kedves Diákok!\nHolnap"),
        ("A &amp; B &quot;C&quot; &lt;3", "A & B \"C\" <3"),
        ("Kedves Tanulók! <strong style=\"color: rgba(34, 3", "Kedves Tanulók!"),  // cut off by KRÉTA's 100-character preview
        ("sor<br>  \n\n  másik<br/>", "sor\nmásik"),
        ("<style>p { color: red }</style><p>Szia</p><SCRIPT type=\"x\">alert(1)</SCRIPT>", "Szia"),  // code isn't text
        ("H&aacute;zi &eacute;s &ouml;r&ouml;m, &Eacute;va &Uuml;", "Házi és öröm, Éva Ü"),  // editors write accents as entities
        ("&#337;sz &#x171;r &apos;x&apos; &ndash; v&eacute;ge&hellip;", "ősz űr 'x' – vége…"),
        ("&amp;lt; &unknown;", "&lt; &unknown;"),  // decoded once; unknown names stay
        ("25&deg;C, x&sup2; &times; 3 &euro; &alpha;", "25°C, x² × 3 € α"),
        ("&Delta;&delta; &frac12; &le; &Auml;&auml; pap&shy;rika &Deg;", "Δδ ½ ≤ Ää paprika &Deg;"),  // names keep their case
        ("hasz\u{AD}ná\u{AD}la\u{AD}tra hasz&#173;nálatra hasz&#xAD;nálatra", "használatra használatra használatra"),  // no hyphens of the sender's making
        ("<!--[if gte mso 9]><xml><w:View>Normal</w:View><w:Zoom>0</w:Zoom>21false</xml><style>p{}</style><![endif]--><p>42. oldal</p>", "42. oldal"),  // Word
        ("<p>42. oldal</p><!--[if gte mso 9]><xml><w:View>Normal", "42. oldal"),  // a comment cut off
        ("<style><!-- p{} </style>42. oldal<!-->, 3. feladat", "42. oldal, 3. feladat"),  // no comment runs on into the text
        ("Ha 3 < 5, akkor igaz", "Ha 3 < 5, akkor igaz"),
        ("<p>Ha 3 < 5, akkor <b>igaz</b></p>", "Ha 3 < 5, akkor igaz"),
        ("<p>bal   \t jobb</p> \n\t \r\n <p> 2.  sor</p>&nbsp;\n&nbsp;<p>vége</p>", "bal   \t jobb\n2.  sor\nvége"),
    ])
    func stripTags(_ html: String, _ text: String) {
        #expect(html.strippingTags == text)
        #expect(html.strippingTags == text, "the remembered one")
    }

    @Test("a long run of spaces in a message doesn't hold the app up")
    func stripLongSpaces() {
        let spaces = String(repeating: " ", count: 8000), started = Date()
        #expect("<p>bal\(spaces)jobb</p>".strippingTags == "bal\(spaces)jobb")
        #expect(Date().timeIntervalSince(started) < 0.5, "a hundredth of a second, not two and a half")
    }

    @Test func cancellationIsNotAnError() {
        #expect(isCancellation(CancellationError()) && isCancellation(URLError(.cancelled)))
        #expect(!isCancellation(URLError(.timedOut)) && !isCancellation(KretaError.http(500)))
    }

    @Test("notice board items and teacher notes with the same KRÉTA id stay separate")
    func messageIds() {
        var s = Snapshot()
        s.messageList = [Message(kreta: FaliujsagElem(uid: "1", ervenyessegKezdete: .now, cim: "Faliújság")),
                         Message(kreta: Feljegyzes(uid: "1", cim: "Feljegyzés", datum: .now))]
        #expect(Set(s.messages.map(\.id)).count == 2)
    }

    @Test("a title's invisible hyphens go: with them a line ended in \"használa-\"")
    func softHyphens() {
        var s = Snapshot()
        s.messageList = [Message(id: "p1", title: "Hasz\u{AD}ná\u{AD}la\u{AD}tra kapott notebook", date: .now, html: "")]
        #expect(s.messages.map(\.title) == ["Használatra kapott notebook"])
    }

    // Pure check: other tests run in parallel and read the shared renames, so don't change them here.
    @Test("renames: trimmed; blank or missing means the original")
    func renames() {
        #expect(Renames.pick("  Matek ", "Matematika") == "Matek")
        #expect(Renames.pick("   ", "Kovács Anna") == "Kovács Anna")
        #expect(Renames.pick(nil, "Kovács Anna") == "Kovács Anna")
    }

    @Test("#29 a refused or broken OAuth redirect ends the login with an error")
    func oauthDenied() throws {
        let base = "https://mobil.e-kreta.hu/ellenorzo-student/prod/oauthredirect"
        #expect(Kreta.redirectOutcome(URL(string: "https://idp.e-kreta.hu/Account/Login?code=c1&state=s")!, state: "s") == nil, "not the redirect: go on")
        #expect(try Kreta.redirectOutcome(URL(string: base + "?code=c1&state=s")!, state: "s")?.get() == "c1")
        for q in ["?error=access_denied&state=s", "?state=s", "?code=c1&state=other", "?code=c1"] {
            guard case .failure? = Kreta.redirectOutcome(URL(string: base + q)!, state: "s") else { Issue.record("\(q) must fail"); continue }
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

    @Test("AUD-028 texts: the first of a month, a server error with what to do")
    func texts() {
        #expect(budapest(2027, 1, 1).until(month: "MMM") == "jan. 1-jéig" && budapest(2027, 4, 16).until(month: "MMM") == "ápr. 16-ig")
        #expect(KretaError.http(500).errorDescription == "A szerver hibát jelzett (500). Próbáld újra később.")
        #expect(KretaError.badAnswer.errorDescription == "A szerver válasza nem értelmezhető. Próbáld újra később.")
        #expect(KretaError.storage.errorDescription == AppStore.notSaved, "one failure, one text")
    }

    @Test("the row being renamed stays while its new name no longer matches the search")
    func renamedRowStays() {
        let shown = Renames.shown(["Matematika", "Fizika"], search: "matek", keep: "Matematika") { _ in "Mate" }
        #expect(shown == ["Matematika"])
    }

    @Test("a message's preview goes on past the greeting's line")
    func messagePreview() {
        #expect("<p>Kedves Diák!</p><p>Holnap rövidített órák lesznek.</p>".preview.split(separator: "\n").count == 1)
    }
}

@Suite("Background refresh, and coming to the front")
struct BackgroundTests {
    @Test("the background task id follows APP_ID")
    func taskID() throws {
        let permitted = try #require(Bundle.main.object(forInfoDictionaryKey: "BGTaskSchedulerPermittedIdentifiers") as? [String])
        #expect(Background.id == (Bundle.main.bundleIdentifier ?? "") + ".refresh")
        #expect(permitted == [Background.id])
    }

    @MainActor @Test("#9 the background refresh is scheduled on the main actor, wherever it's asked from")
    func scheduleOnMain() async {
        Background.lastScheduleOnMain = nil
        await Task.detached { await Background.schedule() }.value
        #expect(Background.lastScheduleOnMain == true)
        #expect(Background.lastRequested.map { $0.timeIntervalSinceNow <= 15 * 60 } == true)
    }

    @MainActor @Test("AUD-019 what runs while the app is open learns that it came to the front")
    func everyHalfMinuteFollowsThePhase() async throws {
        let phase = PhaseSwitch(), seen = Box<[ScenePhase]>([])
        let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: PhaseHost(phase: phase, step: { seen.value.append($0) }))
        window.isHidden = false
        defer { window.isHidden = true }
        await until(2) { !seen.value.isEmpty }
        #expect(seen.value == [.inactive], "launching")
        phase.now = .active
        await until { seen.value.count >= 2 }
        #expect(seen.value == [.inactive, .active])
        phase.now = .background
        for _ in 0..<30 where seen.value.count < 3 { try await Task.sleep(for: .milliseconds(10)) }
        #expect(seen.value == [.inactive, .active], "not in the background")
        phase.now = .active
        await until { seen.value.count >= 3 }
        #expect(seen.value == [.inactive, .active, .active], "back in front: at once")
    }
}

@MainActor @Observable private final class PhaseSwitch { var now = ScenePhase.inactive }
private struct PhaseHost: View {
    let phase: PhaseSwitch
    let step: @MainActor (ScenePhase) -> Void
    var body: some View { Color.clear.modifier(EveryHalfMinute { step($0) }).environment(\.scenePhase, phase.now) }
}

@Suite("Logs")
struct LogSummaryTests {
    @Test("an error's log summary keeps its category and code, not the URL it carries")
    func networkError() {
        let url = URL(string: "https://klik012345001.e-kreta.hu/ellenorzo/V3/Sajat/OrarendElemek?datumTol=2026-12-07")!
        let e = URLError(.notConnectedToInternet, userInfo: [NSURLErrorFailingURLErrorKey: url,
                                                            NSURLErrorFailingURLStringErrorKey: url.absoluteString])
        #expect(String(describing: e).contains("klik012345001"), "the full description leaks the school")
        let s = logSummary(e)
        #expect(s == "URLError -1009")
        #expect(!s.contains("klik") && !s.contains("2026"))
    }

    @Test("app errors, HTTP status and decoding errors by kind and field path")
    func appErrors() {
        #expect(logSummary(KretaError.http(503)) == "KretaError.http(503)")
        #expect(logSummary(KretaError.reauth) == "KretaError.reauth")
        struct Row: Decodable { var credit: Int }
        let s: String
        do { _ = try JSONDecoder().decode(Row.self, from: Data(#"{"credit":"Kovács Anna"}"#.utf8)); Issue.record("decoded"); return }
        catch { s = logSummary(error) }
        #expect(s == "DecodingError.typeMismatch at credit", "\(s)")
        #expect(!s.contains("Kovács"))
    }
}
