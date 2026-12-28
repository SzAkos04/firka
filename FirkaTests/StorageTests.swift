import Foundation
import Testing
import UIKit
@testable import Firka

extension Global {
    /// Settings that survive a restart, and the data the widget reads.
    @Suite("Saved settings", .serialized)
    final class Storage {
        let saved = SavedAppState()  // a login left on the simulator would own the saved file
        let savedRules = HiddenLessons.shared.rules
        let savedRounding = Rounding.load()
        let savedRenames = (Renames.shared.subjects, Renames.shared.teachers)
        deinit {
            HiddenLessons.shared.rules = savedRules
            savedRounding.save()
            (Renames.shared.subjects, Renames.shared.teachers) = savedRenames
        }

        let monday = budapest(2026, 11, 23)

        @Test("hiding and showing again is saved; hiding twice adds one rule")
        func hiddenLessons() throws {
            let h = HiddenLessons.shared
            h.rules = []
            let l = lesson("a", day: monday, from: 480)
            h.hide(.weekly, l)
            h.hide(.once, l)
            #expect(h.rules.count == 1 && h.isHidden(l))
            #expect(h.isHidden(lesson("b", day: monday.adding(days: 7), from: 480)), "next week's too")
            let stored = try JSONDecoder().decode([HideRule].self, from: try #require(UserDefaults.standard.data(forKey: Pref.hiddenLessons)))
            #expect(stored == h.rules)
            h.unhide(lesson("b", day: monday.adding(days: 7), from: 480))
            #expect(h.rules.isEmpty && !h.isHidden(l))
        }

        @Test("undo takes back only the last hide rule")
        func undoOnlyTheNewRule() {
            let h = HiddenLessons.shared
            h.rules = []
            let monday8 = lesson("a", day: monday, from: 480), tuesday = lesson("b", day: monday.adding(days: 1), from: 600)
            h.hide(.weekly, monday8)
            let added = h.hide(.subject, tuesday)
            #expect(h.rules.count == 2)
            h.undo(added)
            #expect(h.rules.map(\.kind) == [.weekly] && h.isHidden(monday8) && !h.isHidden(tuesday))
            #expect(h.hide(.once, monday8) == nil, "already hidden: nothing added, nothing to undo")
        }

        @Test("rounding thresholds are saved; missing ones are 0.5")
        func rounding() {
            Rounding(t: [0.5, 0.6, 0.7, 0.8]).save()
            #expect(Rounding.load() == Rounding(t: [0.5, 0.6, 0.7, 0.8]))
            UserDefaults.standard.removeObject(forKey: Pref.rounding(3))
            #expect(Rounding.load().t[2] == 0.5)
        }

        @Test("renames are saved and used for subjects, lessons and teachers")
        func renames() throws {
            let r = Renames.shared
            r.subjects = ["Matematika": "Matek"]
            r.teachers = ["Kovács Anna": "Anna néni"]
            #expect(UserDefaults.standard.dictionary(forKey: Pref.renameSubjects) as? [String: String] == ["Matematika": "Matek"])
            #expect(try grades(gradeJSON("a", 5, 100)).at(0).subject.name == "Matek")
            #expect(lesson("l", day: monday, from: 480).title == "Matek")
            #expect("Kovács Anna".renamedTeacher == "Anna néni" && "Más Tanár".renamedTeacher == "Más Tanár")
            r.subjects = [:]
            #expect(lesson("l", day: monday, from: 480).title == "Matematika")
        }

        @Test("the widget gets real lessons in time order, without events or hidden ones")
        func widgetLessons() throws {
            HiddenLessons.shared.rules = []
            var s = Snapshot()
            s.lessons = [lesson("2", day: monday, from: 535, subject: "fizika", cancelled: true), lesson("1", day: monday, from: 480, substitute: "X Y"),
                         lesson("e", day: monday, from: 0, event: true), lesson("h", day: monday, from: 600, subject: "rajz")]
            HiddenLessons.shared.hide(.subject, s.lessons[3])
            let w = s.widgetLessons
            #expect(w.map(\.subject) == ["Matematika", "Fizika"])
            #expect(try w.at(0).substituted && !w.at(0).cancelled && w.at(1).cancelled && w.at(0).number == 1)
        }

        @Test("the cache on disk round-trips and feeds the widget file")
        func cacheFile() throws {
            let saved = try? Data(contentsOf: Snapshot.file)
            defer { if let saved { try? saved.write(to: Snapshot.file) } else { Snapshot.delete() } }
            HiddenLessons.shared.rules = []
            var s = Snapshot()
            s.studentName = "Nagy László"
            s.lessons = [lesson("1", day: monday, from: 480)]
            s.save()
            #expect(Snapshot.load()?.studentName == "Nagy László")
            let widget = WidgetData.decode(try Data(contentsOf: Shared.widgetFile))
            #expect(widget.lessons.map(\.subject) == ["Matematika"])
            #expect(widget.syncedWeeks == s.syncedWeeks && widget.updated == s.updated, "with how far it's known")
            try Data("nem json".utf8).write(to: Snapshot.file)
            #expect(Snapshot.load() == nil, "a broken cache is ignored, not a crash")
        }

        @Test("#208 senders in the order they're shown: renamed, Hungarian collation, a tie by the original name")
        func senderOrder() {
            let saved = Renames.shared.teachers
            defer { Renames.shared.teachers = saved }
            Renames.shared.teachers = ["Kovács Anna": "Anna néni", "Zöld Zoltán": "Tanár úr", "Ács Ádám": "Tanár úr"]
            let names: Set = ["Kovács Anna", "Bíró Béla", "Csizmadia Csaba", "Cukor Cecília", "Ábel Ádám", "Zöld Zoltán", "Ács Ádám"]
            #expect(Message.senderOrder(names) == ["Ábel Ádám", "Kovács Anna", "Bíró Béla", "Cukor Cecília", "Csizmadia Csaba", "Ács Ádám", "Zöld Zoltán"],
                    "\(Message.senderOrder(names))")
        }
    }
}

@Suite("Texts")
struct TextTests {
    @Test("absence labels", arguments: [
        ("Igazolt", nil, "Igazolt hiányzás"), ("Igazolatlan", nil, "Igazolatlan hiányzás"),
        ("Igazolando", nil, "Igazolandó hiányzás"), ("Igazolt", 7, "Igazolt késés (7 perc)"),
        ("Igazolando", 5, "Igazolandó késés (5 perc)"),
    ] as [(String, Int?, String)])
    func absenceLabel(_ state: String, _ late: Int?, _ label: String) throws {
        let a = try absences(#"[{"Uid":"1","Tantargy":\#(subjectJSON),"Datum":"2025-11-09T23:00:00Z","IgazolasAllapota":"\#(state)","KesesPercben":\#(late.map(String.init) ?? "null")}]"#)
        #expect(try a.at(0).stateLabel == label)
        #expect(try a.at(0).state.name == String(label.split(separator: " ").at(0)))
    }

    @Test("grade text: number, percent, text grade, short text grade")
    func gradeDisplay() throws {
        let g = try grades(gradeJSON("a", 4, 100),
                           gradeJSON("b", 87, 100, valueType: "Szazalekos"),
                           gradeJSON("c", nil, nil, valueType: "Szoveges", text: "Nem írt"),
                           gradeJSON("d", nil, nil, valueType: "Szoveges", text: "Kiválóan megfelelt", short: "KM"))
        #expect(g.map(\.display) == ["4", "87%", "Nem írt", "KM"])
    }

    @Test("lessons: title from the subject, else the name (cancelled: KretaMappingTests)")
    func lessonTexts() throws {
        let day = budapest(2026, 11, 23)
        #expect(lesson("a", day: day, from: 480, cancelled: true).cancelled)
        var noSubject = lesson("c", day: day, from: 480)
        noSubject.subject = nil
        noSubject.name = "osztályfőnöki"
        #expect(noSubject.title == "Osztályfőnöki")
        noSubject.name = nil
        #expect(noSubject.title == "Óra")
    }

    @Test("messages: notice board, teacher notes and inbox in one list, newest first")
    func messages() throws {
        var s = Snapshot()
        let (list, _) = Message.merge([
            "n": try notices(#"[{"Uid":"1","Cim":"Kirándulás","RogzitoNeve":"Kovács Anna","ErvenyessegKezdete":"2026-11-10T08:00:00Z","Tartalom":"<p>Hétfőn</p>"}]"#),
            "f": try notes(#"[{"Uid":"1","Datum":"2026-11-12T08:00:00Z","Tipus":{"Leiras":"Dicséret"},"Tartalom":"sima","TartalomFormazott":"<b>formázott</b>"}]"#),
            "p": try inbox("[\(inboxJSON(5, subject: "Szülői", text: "eleje"))]"),
        ], old: nil)
        s.messageList = list
        s.messageBodies = ["p5": "teljes"]
        let m = s.messages
        #expect(m.map(\.id) == ["p5", "f1", "n1"])
        #expect(try m.at(1).title == "Dicséret" && m.at(1).html == "<b>formázott</b>", "a note without a title is named by its type")
        #expect(try m.at(0).html == "teljes" && m.at(0).author == "Varga Szabolcs")
        #expect(try m.at(2).title == "Kirándulás" && m.at(2).author == "Kovács Anna")
    }

    @Test("a sync keeps message texts downloaded meanwhile")
    func keepBodies() {
        var synced = Snapshot()
        synced.messageBodies = ["1": "régi"]
        var meanwhile = Snapshot()
        meanwhile.messageBodies = ["1": "régi", "2": "közben letöltve"]
        synced.keepBodies(from: meanwhile)
        #expect(synced.messageBodies == ["1": "régi", "2": "közben letöltve"])
        synced.keepBodies(from: nil)
        #expect(synced.messageBodies?.count == 2)
    }

    @Test("a failed message source keeps its messages")
    func mergeSources() {
        let m = { (id: String, days: Int) in Message(id: id, title: id, date: budapest(2026, 11, 20 + days), html: "") }
        var old = Snapshot()
        old.messageList = [m("n1", 0), m("p1", 1)]
        old.messageSources = ["n", "p"]
        let (list, sources) = Message.merge(["n": [m("n2", 2)], "f": nil, "p": nil], old: old)
        #expect(list.map(\.id) == ["n2", "p1"], "newest first; the failed inbox keeps its message")
        #expect(sources == ["n", "p"], "notes never loaded: still not")
        #expect(Message.merge(["f": [m("f1", 0)]], old: nil).sources == ["f"])
    }

    @Test("unread until the full text is opened")
    func unread() throws {
        var s = Snapshot()
        s.messageList = try notices(#"[{"Uid":"1","Cim":"Kirándulás","ErvenyessegKezdete":"2026-11-10T08:00:00Z"}]"#)
            + inbox("[\(inboxJSON(5, read: false)), \(inboxJSON(6, read: false)), \(inboxJSON(7))]")
        s.messageBodies = ["p6": "megnyitva"]
        #expect(Dictionary(uniqueKeysWithValues: s.messages.map { ($0.id, $0.unread) }) == ["p5": true, "p6": false, "p7": false, "n1": false])
    }

    @Test("a text without a tag keeps its lines, as its preview does", arguments: ["\n", "\r\n"])
    func plainLines(_ end: String) throws {
        let text = "Tk. 45/1, 2" + end + "Mf. 23. oldal, 3 < 5"
        let shown = try #require(HTMLText.render(text)).characters
        let lines = String(shown).split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
        #expect(lines == ["Tk. 45/1, 2", "Mf. 23. oldal, 3 < 5"])
        #expect(try #require(HTMLText.render("<p>egy\nsor</p>")).characters.contains { $0.isNewline } == false, "in HTML a new line is a space")
    }

    @Test("message filter by source and search")
    func messageFilter() {
        let m = [Message(id: "p1", title: "Szülői értekezlet", author: "Varga Szabolcs", date: .now, html: "<p>kedden</p>"),
                 Message(id: "n1", title: "Kirándulás", author: "Igazgatóság", date: .now, html: "<p>Hétfőn indulunk</p>"),
                 Message(id: "f1", title: "Dicséret", author: nil, date: .now, html: "szép munka")]
        #expect(MessageFilter.all.apply(m, search: "").map(\.id) == ["p1", "n1", "f1"])
        #expect(MessageFilter.inbox.apply(m, search: "").map(\.id) == ["p1"])
        #expect(MessageFilter.notices.apply(m, search: "").map(\.id) == ["n1"])
        #expect(MessageFilter.notes.apply(m, search: "").map(\.id) == ["f1"])
        #expect(MessageFilter.all.apply(m, search: "hetfon").map(\.id) == ["n1"], "text, without accents")
        #expect(MessageFilter.all.apply(m, search: "varga").map(\.id) == ["p1"], "sender")
        #expect(MessageFilter.notes.apply(m, search: "varga").isEmpty)
    }

    @MainActor @Test("message HTML follows the text size setting (Dynamic Type)", arguments: [17.0, 28.0])
    func htmlTextSize(size: Double) throws {
        let t = try #require(HTMLText.render("<p>Szia</p>", size: size))
        let font = try #require(t.runs.first?.uiKit.font)
        #expect(abs(font.pointSize - size) < 0.01, "got \(font.pointSize)")
    }

    @MainActor @Test("message HTML: no images or scripts are loaded, colours are dropped")
    func renderHTML() throws {
        let t = try #require(HTMLText.render(#"<p style="color:red">Szia <b>László</b></p><img src="https://example.com/x.png"><script>alert(1)</script>"#))
        let s = String(t.characters)
        #expect(s == "Szia László")
        #expect(!t.runs.contains { $0.uiKit.foregroundColor != nil })
    }

    @Test("Hungarian dates and calendar helpers")
    func dates() {
        let d = budapest(2026, 11, 25, 14, 30)
        #expect(d.startOfWeek == budapest(2026, 11, 23))
        #expect(d.startOfMonth == budapest(2026, 11, 1))
        #expect(budapest(2026, 11, 22).startOfWeek == budapest(2026, 11, 16), "the week starts on Monday")
        #expect(budapest(2026, 3, 28).adding(days: 1) == budapest(2026, 3, 29), "across the clock change")
        #expect(d.hu("MMMd") == "nov. 25.")
    }

    @MainActor @Test("AUD-010 text whose size the HTML sets follows the text size setting too; headings stay larger, superscripts smaller", arguments: [17.0, 53.0])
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

    @MainActor @Test("AUD-010 a list keeps its numbers and bullets, as KRÉTA's editor and Word write them", arguments: [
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
}

extension Global {
    /// iOS keeps Keychain items when the app is deleted, but not its settings: without this, deleting Firka and
    /// installing it again (or a new owner of the phone installing it) would sign in as the previous student.
    @Suite("Reinstall", .serialized)
    final class Reinstall {
        let savedToken = Token.load(), savedSession = NeptunSession.load()
        let defaults = UserDefaults(suiteName: "firka.tests.reinstall")!
        init() { defaults.removePersistentDomain(forName: "firka.tests.reinstall") }
        deinit {
            defaults.removePersistentDomain(forName: "firka.tests.reinstall")
            if let savedToken { savedToken.save() } else { Token.delete() }
            if let savedSession { savedSession.save() } else { NeptunSession.delete() }
        }

        func signIn() {
            testToken().save()
            neptunSession().save()
        }

        @Test("a fresh install forgets old Keychain logins")
        func freshInstall() {
            signIn()
            AppStore.forgetLoginsAfterReinstall(defaults)
            #expect(Token.load() == nil)
            #expect(NeptunSession.load() == nil)
            signIn()
            AppStore.forgetLoginsAfterReinstall(defaults)
            #expect(Token.load() != nil, "only the first launch: a login made since stays")
        }

        @Test("an update of a build from before this keeps the login (its settings are there)")
        func update() {
            signIn()
            defaults.set(Date(), forKey: Pref.lastBackgroundRun)
            AppStore.forgetLoginsAfterReinstall(defaults)
            #expect(Token.load() != nil)
            #expect(NeptunSession.load() != nil)
        }

        @Test("before the first unlock the logins can't be read: nothing is forgotten, nothing marked done")
        func lockedAtLaunch() {
            signIn()
            TestFault.keychainLocked = true
            defer { TestFault.keychainLocked = false }
            #expect(!AppStore.forgetLoginsAfterReinstall(defaults))
            #expect(defaults.object(forKey: Pref.installed) == nil)
            TestFault.keychainLocked = false
            #expect(Token.load() != nil && NeptunSession.load() != nil)
        }

        @Test("#44 the reinstall clean-up counts as done only once the old logins are gone")
        func reinstallCleanup() {
            let d = UserDefaults(suiteName: "audit2-reinstall-\(UUID())")!
            testToken().save()
            TestFault.keychainDeletes = true
            AppStore.forgetLoginsAfterReinstall(d)
            #expect(d.object(forKey: Pref.installed) == nil, "not done: tried again next launch")
            TestFault.keychainDeletes = false
            AppStore.forgetLoginsAfterReinstall(d)
            #expect(Token.load() == nil && d.bool(forKey: Pref.installed))
        }
    }
}

extension Global {
    @Suite("Keychain", .serialized)
    final class KeychainSave {
        struct Item: Codable, Equatable { var value: String }
        /// Encodes like nothing JSONEncoder accepts.
        struct Unencodable: Encodable {
            func encode(to encoder: Encoder) throws {
                throw EncodingError.invalidValue(self, .init(codingPath: [], debugDescription: "test"))
            }
        }
        let account = "firka.tests.keychain"
        init() { Keychain.delete(account: account) }
        deinit { Keychain.delete(account: account) }

        @Test("a value that can't be encoded is a failed save; the stored item stays")
        func encodingFailure() {
            #expect(Keychain.save(Item(value: "first"), account: account))
            #expect(!Keychain.save(Unencodable(), account: account))
            #expect(Keychain.load(Item.self, account: account) == Item(value: "first"))
        }

        @Test("save, update in place, delete")
        func roundTrip() {
            #expect(Keychain.save(Item(value: "a"), account: account))
            #expect(Keychain.save(Item(value: "b"), account: account))
            #expect(Keychain.load(Item.self, account: account) == Item(value: "b"))
            Keychain.delete(account: account)
            #expect(Keychain.load(Item.self, account: account) == nil)
        }
    }
}
