import Network
import SwiftUI
import Testing
import UIKit
import UserNotifications
@testable import Firka

// The external audit of 0bfae98 (AUD-001–034, December 2026): each accepted logic defect, reproduced before its fix.
// How the rows look at other widths and text sizes: RowLayoutTests.

@Suite("External audit: pure logic")
@MainActor struct ExternalAuditTests {
    let monday = budapest(2026, 12, 14)

    @Test("AUD-001 a sync that fails as a whole is every list's failure: said over what is cached, never as an empty list")
    func wholeSyncFailed() {
        var s = Snapshot()
        #expect(ListState.status("grades", data: s, loading: true, syncFailed: false) == .loading, "the first sync")
        s.updated = monday
        s.loadedKinds = ["absences", "homework", "tests"]
        for kind in ["grades", "absences", "homework", "tests"] {
            #expect(ListState.status(kind, data: s, loading: false, syncFailed: false) == .loaded)
            #expect(ListState.status(kind, data: s, loading: false, syncFailed: true) == .failed, "\(kind)")
            #expect(ListState.status(kind, data: s, loading: true, syncFailed: true) == .failed, "\(kind): until a sync succeeds")
        }
        // #210 no zeros above "Nem sikerült betölteni"; cached records keep their counts, with the note
        #expect(HomeLogic.absenceCounters(s, syncFailed: false) && !HomeLogic.absenceCounters(s, syncFailed: true))
        #expect(StatsLogic.absencesNote(s, syncFailed: true) == nil, "nothing cached to say it over")
        s.absences = [Absence(id: "a", subject: Subject(id: "m", raw: "matematika"), date: monday, lessonNumber: 1, late: false, lateMinutes: nil, state: .pending)]
        #expect(HomeLogic.absenceCounters(s, syncFailed: true))
        #expect(StatsLogic.absencesNote(s, syncFailed: true) == "Nem sikerült frissíteni. A korábban letöltött adatok láthatók.")
        #expect(StatsLogic.absencesNote(s, syncFailed: false) == nil)

        #expect(MessageFilter.staleNote([], syncFailed: true) == "Nem sikerült frissíteni. A korábban letöltött üzenetek láthatók.")
        #expect(MessageFilter.staleNote(["Faliújság"], syncFailed: true) == "Nem sikerült frissíteni. A korábban letöltött üzenetek láthatók.")
        #expect(MessageFilter.staleNote(["Üzenetek", "Faliújság"], syncFailed: false)
            == "Nem sikerült frissíteni: Üzenetek, Faliújság. A korábban letöltött üzenetek láthatók.", "#157 by name when only some failed")
        #expect(MessageFilter.staleNote([], syncFailed: false) == nil)
    }

    @Test("Messages during the first sync after a login says it is loading, not that it failed")
    func messagesFirstSync() {
        #expect(MessageFilter.emptyTitle(anyMessages: false, search: "", loaded: false, loading: true) == "Üzenetek betöltése…")
        #expect(MessageFilter.emptyTitle(anyMessages: false, search: "", loaded: false) == "Nem sikerült betölteni az üzeneteket")
    }

    @Test("AUD-010 text whose size the HTML sets follows the text size setting too; headings stay larger, superscripts smaller", arguments: [17.0, 53.0])
    func htmlSizes(size: Double) throws {
        let t = try #require(HTMLText.render("""
            <h3>cím</h3><table><tr><td>cella</td></tr></table>\
            <p><span style="font-size:11.0pt;font-family:'Times New Roman'">word <b>vastag</b></span></p><p><font size="2">betű</font></p>\
            <p>x<sup>2</sup> és <sup style="font-size:8pt">3</sup></p>\
            <h1 style="font-size:16.0pt"><span style="font-size:16.0pt">főcím</span></h1><h2 style="font-size:14pt">alcím</h2>
            """, size: size))
        func font(_ word: String) throws -> UIFont {
            try #require(t.runs.first { String(t[$0.range].characters).contains(word) }?.uiKit.font, "\(word)")
        }
        for word in ["cella", "word", "vastag", "betű", "x"] {
            let f = try font(word)
            #expect(abs(f.pointSize - size) < 0.01, "\(word): \(f.pointSize) pt, not \(size)")
            #expect(f.familyName == UIFont.systemFont(ofSize: 17).familyName, "\(word): \(f.familyName)")
        }
        #expect(try font("vastag").fontDescriptor.symbolicTraits.contains(.traitBold), "bold stays")
        #expect(try font("cím").pointSize > size)
        #expect(try font("főcím").pointSize > font("alcím").pointSize && font("alcím").pointSize > size, "a heading with a size of its own too")
        for power in ["2", "3"] {
            let points = try font(power).pointSize
            #expect(points < size && points > size / 2, "x\(power): \(points)")
        }
    }

    @Test("AUD-010 a list keeps its numbers and bullets, as KRÉTA's editor and Word write them", arguments: [
        ("<ol><li>első</li><li>második <b>rész</b></li></ol><p>utána</p>", "1. első\n2. második rész\nutána"),
        ("<ul>\n<li>egy</li>\n<li>kettő</li>\n</ul>", "• egy\n• kettő"),
        ("<ol start=\"3\"><li>c</li><li value='7'>g</li><li>h</li></ol>", "3. c\n7. g\n8. h"),
        ("<ol type=\"a\"><li>x</li><li>y</li></ol>", "a. x\nb. y"),
        ("<ol style=\"margin:0;list-style-type: upper-roman\"><li>x</li><li>y</li></ol>", "I. x\nII. y"),
        ("<ol><li>x<ul><li>belső</li></ul></li><li>y</li></ol>", "1. x\n\u{2003}• belső\n2. y"),
        ("<ol><li>\n<p>egy</p><p>folytatás</p></li><li><p>kettő</p></li></ol>", "1. egy\nfolytatás\n2. kettő"),  // one number for an item of two paragraphs
        ("<ul><li>egy<li>kettő</ul>", "• egy\n• kettő"),
        ("<ol><li></li><li>kettő</li></ol>", "1. \n2. kettő"),
        ("<p>nincs lista</p><LINK rel=x><p>itt</p>", "nincs lista\nitt"),
    ])
    func htmlLists(html: String, text: String) throws {
        let t = try #require(HTMLText.render(html, size: 28))
        #expect(String(t.characters) == text, "\(String(t.characters).debugDescription)")
        for r in t.runs { #expect(abs((r.uiKit.font?.pointSize ?? 0) - 28) < 0.01) }
    }

    @Test("AUD-011 search finds each kind by its own word, a changed lesson by its state; both count less than a name")
    func searchByKind() throws {
        let now = budapest(2026, 12, 14, 10)
        let math = Subject(id: "m", raw: "matematika"), lit = Subject(id: "i", raw: "irodalom")
        func grade(_ id: String, _ s: Subject) -> Grade {
            Grade(id: id, date: monday, recorded: monday, subject: s, kind: .midYear, value: .grade, number: 5, weight: 100, topic: "Törtek", teacher: "Kovács Anna")
        }
        var s = Snapshot()
        s.tests = [AnnouncedTest(id: "1", date: monday.adding(days: 1), announced: monday, subject: math)]
        s.homework = [Homework(id: "1", subject: lit, html: "42. oldal", given: monday, due: monday.adding(days: 1))]
        s.messageList = [Message(id: "p1", title: "Kirándulás", author: "Varga Szabolcs", date: monday, html: "Hétfőn indulunk")]
        let lessons = [lesson("off", day: monday, from: 660, subject: "fizika", cancelled: true),
                       lesson("sub", day: monday, from: 720, subject: "biológia", substitute: "Fekete Lili"), lesson("on", day: monday, from: 780, subject: "kémia")]
        func index() -> [SearchItem] {
            SearchLogic.index(s, visibleGrades: [grade("1", math), grade("2", lit)], lessons: lessons, verified: weeks(lessons), isHidden: { _ in false }, now: now)
        }
        func found(_ q: String) -> Set<String> {
            Set(SearchLogic.search(q, in: index(), now: now).flatMap { g in g.items.map { "\(g.kind) \($0.id.split(separator: "|")[0].dropFirst(2))" } })
        }
        for q in ["jegy", "jegyek", "Jegy "] { #expect(found(q) == ["grade 1", "grade 2"], "\(q): \(found(q))") }
        for q in ["számonkérés", "szamonkeresek"] { #expect(found(q) == ["test 1"], "\(q): \(found(q))") }
        for q in ["házi", "házi feladat", "házi feladatok"] { #expect(found(q) == ["homework 1"], "\(q): \(found(q))") }
        for q in ["üzenet", "üzenetek"] { #expect(found(q) == ["message p1"], "\(q): \(found(q))") }
        for q in ["elmarad", "elmaradt"] { #expect(found(q) == ["lesson off"], "\(q): \(found(q))") }
        #expect(found("helyettesítés") == ["lesson sub"], "\(found("helyettesítés"))")
        #expect(found("matek jegy") == ["grade 1"], "\(found("matek jegy"))")
        #expect(found("kémia elmarad").isEmpty, "that one is held")
        #expect(found("je").isEmpty && found("ü").isEmpty, "two letters aren't a kind yet: \(found("je")), \(found("ü"))")
        // a name with the same word first
        s.messageList.append(Message(id: "p2", title: "Jegyek lezárása", author: "Igazgatóság", date: monday.adding(days: -30), html: ""))
        #expect(SearchLogic.search("jegy", in: index(), now: now).map(\.kind) == [.message, .grade])
    }

    @Test("AUD-014 averages and differences round one way: exact halves up, as schools do")
    func roundingHalves() {
        #expect((33.0 / 8).hu2 == "4,13" && (801.0 / 200).hu2 == "4,01" && 4.25.hu2 == "4,25" && (35.0 / 8).hu2 == "4,38")
        #expect(4.4975.hu2 == "4,50" && 4.4949.hu2 == "4,49" && 0.0.hu2 == "0,00")
        #expect(0.125.signedHu2 == "+0,13" && (-0.125).signedHu2 == "−0,13" && (-0.004).signedHu2 == "0,00")
        for d in 1...400 {  // every fraction a few weighted grades can give
            for n in stride(from: d, through: 5 * d, by: 7) {
                let exact = (200 * n + d) / (2 * d)  // the hundredths, halves up, in whole numbers
                #expect((Double(n) / Double(d)).hu2 == "\(exact / 100),\(exact % 100 < 10 ? "0" : "")\(exact % 100)", "\(n)/\(d)")
            }
        }
    }

    @Test("AUD-015 the report card's forecast, subject by subject: the half-year's until its grade is there, then the year's")
    func forecastPerSubject() throws {
        func g(_ subject: String, _ n: Int, _ kind: Grade.Kind = .midYear) -> Grade {
            Grade(id: "\(subject)\(n)\(kind)", date: monday, recorded: monday, subject: Subject(id: subject, raw: subject), kind: kind, value: .grade, number: n, weight: 100)
        }
        func row(_ s: String, _ all: [Grade]) throws -> ReportRow { try #require(all.reportCard(Rounding()).first { $0.subject.id == s }) }
        var all = [g("a", 5), g("b", 3)]
        #expect(try row("a", all).expected(.half) == 5 && row("b", all).expected(.half) == 3 && row("a", all).expected(.end) == nil, "before any")
        all.append(g("a", 4, .halfYear))
        #expect(try row("a", all).expected(.end) == 5 && row("a", all).expected(.half) == nil)
        #expect(try row("b", all).expected(.half) == 3 && row("b", all).expected(.end) == nil, "still to come")
        let january = all.reportCard(Rounding())
        #expect(GradesLogic.termAverage(january, .half) == "3,50", "every subject's, given or expected")
        #expect(GradesLogic.termAverage(january, .end) == "–", "only some subjects' forecasts: no average to compare it with")
        all.append(g("b", 2, .halfYear))
        #expect(GradesLogic.termAverage(all.reportCard(Rounding()), .half) == "3,00" && GradesLogic.termAverage(all.reportCard(Rounding()), .end) == "4,00")
        // June: the first year-end grade ends the half-year's forecasts, the others keep the year's
        all += [g("c", 4), g("a", 5, .yearEnd)]
        #expect(try row("a", all).expected == nil && row("b", all).expected(.end) == 3)
        #expect(try row("c", all).expected(.half) == nil && row("c", all).expected(.end) == 4, "one without a half-year grade")
    }

    @Test("AUD-023 the week's title: one month named once, and every school week's on one line at the default text")
    func weekTitles() {
        #expect(TimetableNav.weekTitle(budapest(2026, 12, 21), budapest(2026, 12, 25)) == "dec. 21–25.")
        #expect(TimetableNav.weekTitle(budapest(2026, 12, 28), budapest(2027, 1, 1)) == "dec. 28. – jan. 1.")
        for i in 0..<42 {
            let week = budapest(2026, 8, 31).adding(days: 7 * i)
            for last in 4...6 {  // a working Saturday or Sunday too
                let title = TimetableNav.weekTitle(week, week.adding(days: last))
                #expect(title.width(.headline, .large) <= TimetableNav.titleWidth, "\(title): \(title.width(.headline, .large))")
            }
        }
    }

    @Test("AUD-024 said, not only drawn: a hidden lesson shown again, a surprise's type and weight, a lesson's marks")
    func spokenRows() {
        var l = lesson("l", day: monday, from: 480)
        #expect(l.spokenRow(hidden: false, test: nil) == l.spoken)
        #expect(l.spokenRow(hidden: true, test: nil) == "\(l.spoken), elrejtve")
        #expect(l.spokenMarks(test: false) == "")
        l.homeworkID = "h"
        #expect(l.spokenMarks(test: true) == "számonkérés, házi feladat")

        var g = Grade(id: "g", date: monday, recorded: monday, subject: Subject(id: "m", raw: "matematika"), kind: .midYear, value: .grade, number: 5,
                      weight: 200, mode: "Írásbeli témazáró dolgozat")
        #expect(NewGradeRow.spoken(g, hidden: true) == "Új Matematika jegy, rejtve, Írásbeli témazáró dolgozat · 200%")
        #expect(NewGradeRow.spoken(g, hidden: false) == "Matematika: 5, Írásbeli témazáró dolgozat · 200%")
        (g.mode, g.weight) = (nil, 100)
        #expect(NewGradeRow.spoken(g, hidden: true) == "Új Matematika jegy, rejtve" && NewGradeRow.spoken(g, hidden: false) == "Matematika: 5", "nothing more to say")
    }

    @Test("The new grades' rows: at most three at first, and as many as it takes to keep a hidden one in view")
    func newGradeRowsInView() {
        #expect(NewGradesSection.count(hidden: [false, false, false, true]) == 4, "a newer grade after three revealed")
        #expect(NewGradesSection.count(hidden: Array(repeating: true, count: 8)) == 3)
        #expect(NewGradesSection.count(hidden: [false, true, true, true]) == 3)
        #expect(NewGradesSection.count(hidden: [true, true]) == 2)
    }

    @Test("AUD-027 the widget's last known day stays in one piece")
    func widgetKnownDay() {
        var e = WidgetEntryData(date: monday, shown: .unknown)
        #expect(e.knownLine == nil)
        e.knownUntil = budapest(2027, 1, 3)
        #expect(e.knownLine == "Az órarended jan.\u{A0}3\u{2011}ig ismert.")
    }

    @Test("AUD-012 grades that failed on their own: said on Home and in its details, never as current; an older file's always loaded")
    func gradesFailedAlone() {
        var s = Snapshot()
        s.updated = monday
        s.loadedKinds = ["tests"]  // a file from before grades could fail alone
        #expect(s.loadedHistory.contains("grades"))
        func state() -> HomeLogic.Source.State? { HomeLogic.sources(s, syncFailed: false, freshness: .fresh, now: monday).first { $0.name == "Jegyek" }?.state }
        #expect(state() == .fresh)
        s.failed = ["grades"]
        #expect(!s.loadedHistory.contains("grades") && state() == .missing, "never loaded")
        s.loadedKinds = ["tests", "grades"]
        #expect(s.loadedHistory.contains("grades") && state() == .cached)
        #expect(ListState.status("grades", data: s, loading: false, syncFailed: false) == .failed)
        #expect(HomeLogic.staleNote([.grades], failed: s.failed) == "Nem sikerült frissíteni: jegyek." && HomeLogic.staleNote([.surprise], failed: s.failed) != nil)
        #expect(HomeLogic.staleNote([.today], failed: s.failed) == nil, "no grades shown")
    }

    @Test("AUD-028 texts: the first of a month, iOS's own name for its switch, a server error with what to do")
    func texts() {
        #expect(budapest(2027, 1, 1).until(month: "MMM") == "jan. 1-jéig" && budapest(2027, 4, 16).until(month: "MMM") == "ápr. 16-ig")
        #expect(Notifier.blocker(auth: .authorized, refresh: .denied, lowPower: false)
            == "Az Appfrissítés a háttérben ki van kapcsolva, ezért a Firka csak megnyitva frissül.")
        #expect(Notifier.blocker(auth: .denied, refresh: .available, lowPower: false) == "A Firka értesítései ki vannak kapcsolva az iOS Beállításokban.")
        #expect(KretaError.http(500).errorDescription == "A szerver hibát jelzett (500). Próbáld újra később.")
        #expect(KretaError.badAnswer.errorDescription == "A szerver válasza nem értelmezhető. Próbáld újra később.")
        #expect(KretaError.storage.errorDescription == AppStore.notSaved, "one failure, one text")
    }

    @Test("AUD-033 a hidden lesson without a number: its time as everywhere else")
    func hiddenLessonTime() {
        #expect(HideRule(.weekly, for: lesson("a", day: monday, from: 480, number: nil)).summary == "Minden hétfő · 8:00")
        #expect(HideRule(.once, for: lesson("b", day: monday, from: 645, number: nil)).summary == "Csak dec. 14. · 10:45")
    }

    @Test("AUD-019 what runs while the app is open learns that it came to the front")
    func everyHalfMinuteFollowsThePhase() async throws {
        let phase = PhaseSwitch(), seen = Box<[ScenePhase]>([])
        let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: PhaseHost(phase: phase, step: { seen.value.append($0) }))
        window.isHidden = false
        defer { window.isHidden = true }
        for _ in 0..<200 where seen.value.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        #expect(seen.value == [.inactive], "launching")
        phase.now = .active
        for _ in 0..<100 where seen.value.count < 2 { try await Task.sleep(for: .milliseconds(10)) }
        #expect(seen.value == [.inactive, .active])
        phase.now = .background
        for _ in 0..<30 where seen.value.count < 3 { try await Task.sleep(for: .milliseconds(10)) }
        #expect(seen.value == [.inactive, .active], "not in the background")
        phase.now = .active
        for _ in 0..<100 where seen.value.count < 3 { try await Task.sleep(for: .milliseconds(10)) }
        #expect(seen.value == [.inactive, .active, .active], "back in front: at once")
    }
}

@MainActor @Observable private final class PhaseSwitch { var now = ScenePhase.inactive }
private struct PhaseHost: View {
    let phase: PhaseSwitch
    let step: @MainActor (ScenePhase) -> Void
    var body: some View { Color.clear.modifier(EveryHalfMinute { step($0) }).environment(\.scenePhase, phase.now) }
}

extension Global {
    @MainActor @Suite("External audit: app state and network", .serialized)
    final class ExternalAuditAppState {
        @Test("AUD-004 a message's HTML asks nothing of any server when it's shown")
        func htmlLoadsNothing() async throws {
            let server = try Loopback()
            defer { server.stop() }
            let h = server.address + "/"
            // the server is there and would be seen
            _ = try await URLSession.shared.data(from: URL(string: h + "control")!)
            #expect(server.paths == ["/control"])
            for html in ["<img src=\"\(h)img\">", "<div style=\"background-image:url(\(h)background)\">a</div>", "<p style=\"content:url(\(h)content)\">a</p>",
                         "<table background=\"\(h)table\"><tr><td>a</td></tr></table>", "<body background=\"\(h)body\">a</body>",
                         "<ul style=\"list-style-image:url(\(h)list)\"><li>a</li></ul>", "<input type=image src=\"\(h)input\">a",
                         "<video poster=\"\(h)poster\" src=\"\(h)video\"></video>a", "<object data=\"\(h)object\"></object>a", "<embed src=\"\(h)embed\">a",
                         "<svg><image href=\"\(h)svg\" width=1 height=1 /></svg>a", "<style>body{background:url(\(h)unclosed)}a",
                         "<frameset><frame src=\"\(h)frame\"></frameset>", "<base href=\"\(h)\"><table background=\"base\"><tr><td>a</td></tr></table>"] {
                _ = HTMLText.render(html)
            }
            try await Task.sleep(for: .milliseconds(300))
            #expect(server.paths == ["/control"], "\(server.paths.dropFirst())")
            #expect(HTMLText.render("<p>Szia, <b>világ</b> &eacute;</p>").map { String($0.characters) } == "Szia, világ é", "its own text and style stay")
        }

        @Test("AUD-007 iOS keeps no answer: another account asking the same address gets its own", arguments: ["", "Cache-Control: private, max-age=3600\r\n"])
        func nothingCached(headers: String) async throws {
            let server = try Loopback(headers: headers)
            defer { server.stop() }
            var r = URLRequest(url: URL(string: server.address + "/ellenorzo/v3/sajat/Ertekelesek")!)
            for account in ["Bearer A", "Bearer B"] {
                r.setValue(account, forHTTPHeaderField: "authorization")
                let (data, _) = try await URLSession.shared.data(for: r)
                #expect(String(decoding: data, as: UTF8.self) == account)
            }
            #expect(server.paths.count == 2)
            #expect(URLSession.shared.configuration.urlCache?.cachedResponse(for: r) == nil && URLCache.shared.cachedResponse(for: r) == nil)
        }

        @Test("AUD-017 scrolling the search's results puts the keyboard away")
        func searchScrollsTheKeyboardAway() async throws {
            let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
            let window = UIWindow(windowScene: scene)
            window.rootViewController = UIHostingController(rootView: NavigationStack { SearchView() }.environment(AppStore()))
            window.isHidden = false
            defer { window.isHidden = true }
            func list(_ v: UIView) -> UICollectionView? { v as? UICollectionView ?? v.subviews.lazy.compactMap(list).first }
            for _ in 0..<200 where list(window) == nil { try await Task.sleep(for: .milliseconds(10)) }
            // left to itself the searchable list has .none; UI tests can't see it, they type without a keyboard on screen
            #expect(try #require(list(window)).keyboardDismissMode == .onDragWithAccessory)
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

/// A real web server on this machine, for what `Stub` (a URLProtocol) can't show: iOS's own cache, and what WebKit loads.
/// Every answer is the request's own Authorization, with `headers` added.
private final class Loopback: @unchecked Sendable {
    private let listener: NWListener, lock = NSLock()
    private var log: [String] = []
    /// The paths asked for, in order.
    var paths: [String] { lock.withLock { log } }
    var address: String { "http://127.0.0.1:\(listener.port?.rawValue ?? 0)" }

    init(headers: String = "") throws {
        let local = NWParameters.tcp
        local.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        listener = try NWListener(using: local)
        let ready = DispatchSemaphore(value: 0), queue = DispatchQueue(label: "loopback")
        listener.stateUpdateHandler = { if case .ready = $0 { ready.signal() } }
        listener.newConnectionHandler = { [weak self] c in
            guard let self else { return c.cancel() }
            c.start(queue: queue)
            c.receive(minimumIncompleteLength: 1, maximumLength: 65536) { data, _, _, _ in
                let lines = String(decoding: data ?? Data(), as: UTF8.self).components(separatedBy: "\r\n")
                guard let path = lines[0].split(separator: " ").dropFirst().first else { return c.cancel() }
                self.lock.withLock { self.log.append(String(path)) }
                let body = lines.first { $0.lowercased().hasPrefix("authorization: ") }.map { String($0.dropFirst(15)) } ?? ""
                let head = "HTTP/1.1 200 OK\r\nContent-Type: text/plain\r\n\(headers)Content-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n"
                c.send(content: Data((head + body).utf8), completion: .contentProcessed { _ in c.cancel() })
            }
        }
        listener.start(queue: queue)
        guard ready.wait(timeout: .now() + 5) == .success else { throw URLError(.cannotConnectToHost) }
    }
    func stop() { listener.cancel() }
}
