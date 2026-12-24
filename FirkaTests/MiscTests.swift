import CryptoKit
import Foundation
import Testing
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
        ("<!--[if gte mso 9]><xml><w:View>Normal</w:View><w:Zoom>0</w:Zoom>21false</xml><style>p{}</style><![endif]--><p>42. oldal</p>", "42. oldal"),  // Word
        ("<p>42. oldal</p><!--[if gte mso 9]><xml><w:View>Normal", "42. oldal"),  // a comment cut off
        ("<style><!-- p{} </style>42. oldal<!-->, 3. feladat", "42. oldal, 3. feladat"),  // no comment runs on into the text
        ("Ha 3 < 5, akkor igaz", "Ha 3 < 5, akkor igaz"),
        ("<p>Ha 3 < 5, akkor <b>igaz</b></p>", "Ha 3 < 5, akkor igaz"),
    ])
    func stripTags(_ html: String, _ text: String) {
        #expect(html.strippingTags == text)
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

    @Test func absenceLabels() throws {
        let late = try absences(#"[{"Uid":"1","Tantargy":\#(subjectJSON),"Datum":"2025-11-09T23:00:00Z","Tipus":{"Nev":"Keses"},"KesesPercben":7,"IgazolasAllapota":"Igazolt"},{"Uid":"2","Tantargy":\#(subjectJSON),"Datum":"2025-11-09T23:00:00Z","Tipus":{"Nev":"hianyzas"},"IgazolasAllapota":"Igazolatlan"}]"#)
        #expect(late[0].late && late[0].stateLabel == "Igazolt késés (7 perc)")
        #expect(!late[1].late && late[1].stateShort == "Igazolatlan")
    }

    // Pure check: other tests run in parallel and read the shared renames, so don't change them here.
    @Test("renames: trimmed; blank or missing means the original")
    func renames() {
        #expect(Renames.pick("  Matek ", "Matematika") == "Matek")
        #expect(Renames.pick("   ", "Kovács Anna") == "Kovács Anna")
        #expect(Renames.pick(nil, "Kovács Anna") == "Kovács Anna")
    }

    @Test func hungarianNumbers() {
        #expect(4.386.hu2 == "4,39" && 4.384.hu2 == "4,38" && 5.0.hu2 == "5,00")
    }
}

@Suite("Background refresh")
struct BackgroundTests {
    @Test("the background task id follows APP_ID")
    func taskID() throws {
        let permitted = try #require(Bundle.main.object(forInfoDictionaryKey: "BGTaskSchedulerPermittedIdentifiers") as? [String])
        #expect(Background.id == (Bundle.main.bundleIdentifier ?? "") + ".refresh")
        #expect(permitted == [Background.id])
    }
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
