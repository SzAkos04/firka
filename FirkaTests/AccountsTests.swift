import Foundation
import Testing
import WebKit
@testable import Firka

extension Global {
    /// Several accounts against the fake KRÉTA and Neptun: whatever is cut short, refused or crosses a change of account, one
    /// student's data never stands with another's login, and no login or setting is lost.
    @MainActor @Suite("Several accounts", .serialized, .timeLimit(.minutes(1)))
    final class AccountsTests {
        private let saved = SavedAppState()
        private let defaults = UserDefaults.standard
        init() { Outbox.shared.reset() }

        // MARK: Students

        /// A and B at KRÉTA, N and M at one Neptun. Everything of theirs carries the letter.
        private func login(_ who: String, id: UUID? = UUID()) -> Login {
            switch who {
            case "N", "M": .neptun(neptunSession(who, cookies: ["rt": who], loginID: id))
            default: Login.kreta(testToken(access: "acc\(who)", refresh: "ref\(who)", user: "user\(who)")).with(id: id)
            }
        }

        private func who(_ login: Login?) -> String {
            switch login {
            case .kreta(let t)?: String(t.username.suffix(1))
            case .neptun(let s)?: s.cookies["rt"] ?? "?"
            case nil: "-"
            }
        }

        private func snapshot(_ who: String, id: UUID?) -> Snapshot {
            var s = cachedSnapshot(["N", "M"].contains(who) ? "" : "Diák \(who)", age: 0)
            s.ownerID = id
            s.schoolName = "Iskola \(who)"
            s.university = ["N", "M"].contains(who)
            s.grades = [grade("g\(who)", 5, on: Date().adding(days: -3))]
            s.lessons = [lesson("l\(who)", day: Date().startOfDay, from: 23 * 60 + 50, minutes: 5, subject: "tárgy\(who)")]
            s.syncedWeeks = [Date().startOfWeek, Date().startOfWeek.adding(days: 7)]
            s.messageBodies = ["p1": "titok \(who)"]
            s.loadedKinds = ["grades", "absences", "homework", "tests"]
            return s
        }

        /// Every setting of an account, each with the letter in it.
        private func mark(_ s: AppStore, _ who: String) {
            HiddenLessons.shared.rules = [HideRule(.subject, for: lesson("x", day: Date(), from: 600, subject: "rejtett\(who)"))]
            Renames.shared.subjects = ["Tárgy\(who)": "Név \(who)"]
            Renames.shared.teachers = ["Tanár": "Tanár \(who)"]
            OwnMarks.shared.goals = ["mat": .average(who == "A" ? 4.5 : 3.5)]
            OwnMarks.shared.doneHomework = ["h\(who)"]
            OwnMarks.shared.recapOpened = "2026/27 \(who)"
            s.seenGrades = ["g\(who)", "régi\(who)"]
            defaults.set(true, forKey: Pref.serverPush)
            Pref.setJSON(ServerPush.Prefs.Account(iss: "i", user: who), Pref.serverAccount)
            Pref.setJSON(ServerPush.Prefs.Account(iss: "i", user: who), Pref.serverPause)
            defaults.set(true, forKey: Pref.serverTakeover)
            defaults.set(who == "A" ? 1 : 2, forKey: Pref.serverTakeoverBasis)
            defaults.set(who == "A" ? 3 : 4, forKey: Pref.serverTakeoverVersion)
            Pref.setJSON("prefs \(who)", Pref.serverTakeoverPrefs)
            for k in [Pref.serverConflict, Pref.serverUnsent, Pref.calendarSync, Pref.loginPostponed] { defaults.set(true, forKey: k) }
            defaults.set("cal \(who)", forKey: Pref.calendarID)
            defaults.set("source \(who)", forKey: Pref.calendarSource)
            Pref.setJSON(CalendarExport.State(notice: who), Pref.calendarAuto)
        }

        /// The account's settings as they are saved, whatever type, in no order; a switch that is off or an empty list is as
        /// good as none.
        private func settings() -> NSDictionary {
            var all: [String: Any] = [:]
            for k in Accounts.keys {
                var v = defaults.object(forKey: k)
                if let data = v as? Data { v = try? JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed) }
                if (v as? [Any])?.isEmpty == true || (v as? [String: Any])?.isEmpty == true || v as? Bool == false { v = nil }
                all[k] = v
            }
            all[Pref.seenGrades] = (all[Pref.seenGrades] as? [String]).map(Set.init)
            return all as NSDictionary
        }

        /// The settings each of them had when last active.
        private var had: [String: NSDictionary] = [:]

        /// `active` signed in with everything of its own, `parked` below it: made by the app itself, one after the other.
        /// - legacy: `active`'s login is from before ids, as is its snapshot.
        private func world(_ active: String, parked: [String] = [], legacy: Bool = false) -> AppStore {
            Stub.start { _ in .init(status: 503, body: "") }
            Accounts.forgetAll()
            for k in Accounts.keys { defaults.removeObject(forKey: k) }
            had = [:]
            for (i, name) in (parked + [active]).enumerated() {
                let id = legacy && parked.isEmpty ? nil : UUID(), l = login(name, id: id)
                if i == 0 {
                    #expect(l.save())
                } else {
                    #expect(Accounts.change(to: l, keep: true))
                }
                #expect(snapshot(name, id: id).save())
                let s = AppStore()
                mark(s, name)
                s.data.writeWidgetData()  // as after any rename
                had[name] = settings()
                #expect(had[name]?.count == Accounts.keys.count, "a key without a value proves nothing: \(Accounts.keys.filter { had[name]?[$0] == nil })")
            }
            return AppStore()
        }

        /// A new launch: nothing in memory but what is stored.
        private func launch() -> AppStore {
            TestFault.steps = nil
            return AppStore()
        }

        /// What must hold whenever the app is up: one active account, all of it its own, and every other one parked whole.
        private func check(_ s: AppStore, active: String, parked: Set<String>, new: Set<String> = [], _ note: String, _ at: SourceLocation = #_sourceLocation) throws {
            let note = Comment(rawValue: note), login = Login.active
            #expect(who(login) == active && who(s.signedInAs) == active && s.loggedIn, note, sourceLocation: at)
            #expect(s.data.ownerID == login?.id, note, sourceLocation: at)
            #expect(defaults.string(forKey: Pref.settingsOwner) == login.map { $0.id?.uuidString ?? "legacy" }, note, sourceLocation: at)
            let widget = WidgetData.decode(try? Data(contentsOf: Shared.widgetFile)).lessons.map(\.subject)
            if new.contains(active) {
                #expect(s.data.grades.isEmpty && s.data.studentName.isEmpty && Snapshot.load() == nil && widget.isEmpty, note, sourceLocation: at)
                #expect(settings().count == 0, "\(note): \(settings())", sourceLocation: at)
            } else {
                #expect(s.data.grades.map(\.id) == ["g\(active)"] && s.data.messageBodies == ["p1": "titok \(active)"], note, sourceLocation: at)
                #expect(Snapshot.load()?.grades.map(\.id) == ["g\(active)"], note, sourceLocation: at)
                #expect(widget == ["Név \(active)"], "\(note): \(widget)", sourceLocation: at)
                #expect(settings() == had[active], "\(note): \(settings())", sourceLocation: at)
                #expect(s.seenGrades == ["g\(active)", "régi\(active)"] && s.loginPostponed, note, sourceLocation: at)
                #expect(HiddenLessons.shared.rules.map(\.subject) == ["Rejtett\(active)"] && Renames.shared.teachers == ["Tanár": "Tanár \(active)"]
                        && OwnMarks.shared.doneHomework == ["h\(active)"], note, sourceLocation: at)
            }
            let list = try #require(Accounts.all(), sourceLocation: at)
            #expect(Set(list.map { who($0.login) }) == parked && list.count == parked.count, "\(note): \(list.map { who($0.login) })", sourceLocation: at)
            #expect(Set(s.parked.map(\.id)) == Set(list.map(\.id)), note, sourceLocation: at)
            for p in list { #expect(p.login.id == p.id && FileManager.default.fileExists(atPath: Accounts.folder(p.id).path), note, sourceLocation: at) }
        }

        /// ...and each parked one comes back whole.
        private func checkAll(_ s: AppStore, active: String, parked: Set<String>, _ note: String, _ at: SourceLocation = #_sourceLocation) throws {
            try check(s, active: active, parked: parked, note, at)
            var now = active, rest = parked
            for name in parked.sorted() + [active] where name != now {
                let id = try #require(Accounts.all()?.first { who($0.login) == name }?.id, sourceLocation: at)
                #expect(s.switchAccount(to: id), sourceLocation: at)
                rest.insert(now)
                rest.remove(name)
                now = name
                try check(s, active: now, parked: rest, "\(note), then \(name)", at)
            }
            let files = Set((try? FileManager.default.contentsOfDirectory(atPath: Accounts.folder.path)) ?? [])
            _ = launch()
            #expect(Token.load() == nil || NeptunSession.load() == nil, "\(note)", sourceLocation: at)
            let left = Set((try? FileManager.default.contentsOfDirectory(atPath: Accounts.folder.path)) ?? [])
            #expect(try left == Set(#require(Accounts.all()).map(\.id.uuidString)) && left.isSubset(of: files), "\(note): only the parked ones' folders are left", sourceLocation: at)
        }

        // MARK: There and back

        @Test("everything stays with its own account over switching there and back, KRÉTA and Neptun mixed; the device's settings stay the device's")
        func thereAndBack() throws {
            let s = world("A", parked: ["N", "M", "B"])
            defaults.set(0.7, forKey: Pref.rounding(2))
            defaults.set(9, forKey: Pref.serverVersion)
            defaults.set(9, forKey: Pref.calendarRun)
            defer { [Pref.rounding(2), Pref.serverVersion, Pref.calendarRun].forEach(defaults.removeObject) }
            try FileManager.default.createDirectory(at: Firka.Attachment.folder, withIntermediateDirectories: true)
            HTTPCookieStorage.shared.setCookie(HTTPCookie(properties: [.name: "s", .value: "A", .domain: "x.e-kreta.hu", .path: "/"])!)
            let (marker, generation) = (AppStore.account, s.accountGeneration)
            HiddenLessons.shared.undoable = HiddenLessons.shared.rules.first
            #expect(try s.switchAccount(to: s.parked.at(0).id))
            #expect(AppStore.account != marker && s.accountGeneration != generation && HiddenLessons.shared.undoable == nil)
            #expect(!FileManager.default.fileExists(atPath: Firka.Attachment.folder.path))
            #expect(HTTPCookieStorage.shared.cookies?.contains { $0.domain.hasSuffix("e-kreta.hu") } != true)
            #expect(s.switchAccount(to: try #require(s.parked.first { who($0.login) == "A" }).id))
            try checkAll(s, active: "A", parked: ["N", "M", "B"], "back")
            #expect(Rounding.load().t[1] == 0.7 && defaults.integer(forKey: Pref.serverVersion) == 9 && defaults.integer(forKey: Pref.calendarRun) == 9)
        }

        @Test("the list keeps its order: the one that leaves takes the place of the one that comes; names, or the university")
        func list() throws {
            let s = world("A", parked: ["N", "M", "B"])
            #expect(s.parked.map { who($0.login) } == ["B", "M", "N"])
            #expect(try s.switchAccount(to: s.parked.at(1).id))
            #expect(s.parked.map { who($0.login) } == ["B", "A", "N"] && who(s.signedInAs) == "M")
            #expect(s.label == AccountLabel(name: "", school: "Iskola M", login: nil) && s.label.title == "Iskola M" && s.label.detail == nil)
            #expect(try s.parked.at(1).label.title == "Diák A" && s.parked.at(1).label.full == "Diák A, Iskola A")
            #expect(AccountLabel(name: "", school: nil, login: login("B")).title == "userB", "before its first sync")
        }

        @Test("a double tap on two accounts: both changes are whole, the last one stands; on the same one: one change")
        func doubleTap() throws {
            let s = world("A", parked: ["N", "B"]), (b, n) = try (s.parked.at(0).id, s.parked.at(1).id)
            #expect(s.switchAccount(to: b) && s.switchAccount(to: n))
            try check(s, active: "N", parked: ["A", "B"], "two")
            let marker = AppStore.account
            #expect(s.switchAccount(to: n) && AppStore.account == marker)
            #expect(!s.switchAccount(to: UUID()) && s.error == AppStore.switchFailed, "one that isn't there")
            try checkAll(launch(), active: "N", parked: ["A", "B"], "two")
        }

        // MARK: Cut short

        /// All that outlives a kill: the logins, the files and the settings. Taken once and put back, a start needs no building anew.
        private struct Stored: Equatable {
            private static let keys = Accounts.keys + [Pref.settingsOwner, Pref.installed, Pref.demo]
            private static let roots = [Snapshot.file, Shared.widgetFile, Accounts.folder]
            private let kreta = Token.load(), neptun = NeptunSession.load(), parked = Accounts.all()
            /// Nobody was ever parked: no list, which isn't the same as an empty one.
            private let noList = Keychain.isMissing(account: Accounts.key)
            private var settings: [String: Any] = [:], files: [URL: Data] = [:]
            private let marker = UserDefaults.standard.object(forKey: Pref.account)

            init() {
                for k in Self.keys { settings[k] = UserDefaults.standard.object(forKey: k) }
                for root in Self.roots {
                    files[root] = try? Data(contentsOf: root)
                    for name in (try? FileManager.default.subpathsOfDirectory(atPath: root.path)) ?? [] {
                        let file = root.appendingPathComponent(name)
                        files[file] = try? Data(contentsOf: file)
                    }
                }
                content = read()
            }

            /// - over: what is there now, if that is known: only the logins that differ go back to the Keychain, the slowest part.
            func putBack(over now: Stored? = nil) throws {
                func differs(_ login: String) -> Bool { now.map { $0.content[login] != content[login] } ?? true }
                if differs("kreta") { #expect(kreta?.save() ?? Token.delete()) }
                if differs("neptun") { #expect(neptun?.save() ?? NeptunSession.delete()) }
                if differs("parked") { #expect(noList ? Keychain.delete(account: Accounts.key) : Keychain.save(try #require(parked), account: Accounts.key)) }
                for root in Self.roots { try? FileManager.default.removeItem(at: root) }
                for (file, data) in files {
                    try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try data.write(to: file)
                }
                for k in Self.keys where UserDefaults.standard.object(forKey: k) as? NSObject != settings[k] as? NSObject {  // each one set is a trip to cfprefsd
                    UserDefaults.standard.set(settings[k], forKey: k)
                }
                UserDefaults.standard.set(marker, forKey: Pref.account)
            }

            /// Not `Pref.account`: a random marker, new at every change.
            static func == (a: Self, b: Self) -> Bool { a.content == b.content }
            private var content: [String: String] = [:]
            private func read() -> [String: String] {
                var all = Dictionary(uniqueKeysWithValues: files.map { ($0.path, Self.text($1)) } + settings.map { ($0, Self.text($1)) })
                let logins: [(String, (any Encodable)?)] = [("kreta", kreta), ("neptun", neptun), ("parked", noList ? nil : parked)]
                for (name, login) in logins { all[name] = login.flatMap { try? JSONEncoder().encode($0) }.map(Self.text) }
                return all
            }
            /// What is in it, not how it lies there: the keys of an object and the members of a Set (the only lists of plain strings) are
            /// written in no order.
            private static func text(_ value: Any) -> String {
                switch value {
                case let d as Data:
                    ((try? JSONSerialization.jsonObject(with: d, options: .fragmentsAllowed)) ?? (try? PropertyListSerialization.propertyList(from: d, format: nil)))
                        .map(text) ?? d.base64EncodedString()
                case let o as [String: Any]: "{" + o.sorted { $0.key < $1.key }.map { $0 + ":" + text($1) }.joined(separator: ",") + "}"
                case let set as [String]: "[" + set.sorted().joined(separator: ",") + "]"
                case let list as [Any]: "[" + list.map(text).joined(separator: ",") + "]"
                default: "\(value)"
                }
            }
        }

        /// `act` killed after each of its steps in turn, the next launch killed after each of its own too, then a whole one.
        /// Many of those kills leave the very same behind: a launch from that is checked once, and killed after each of its steps once.
        private func cutShort(_ start: () throws -> AppStore, _ act: (AppStore) async -> Void, check: (AppStore, String) throws -> Void) async throws {
            _ = try start()
            let begin = Stored()
            try begin.putBack()
            #expect(begin == Stored(), "the start, put back, is as it was")
            var checked: [Stored] = [], swept: [Stored] = [], seen = 0
            var now: Stored?  // what is there, as long as that is known
            func wholeLaunch(_ left: Stored, _ note: String) throws {
                now = left
                if checked.contains(left) { return }
                checked.append(left)
                now = nil
                try check(launch(), note)
            }
            for n in 0... {
                try begin.putBack(over: now)
                let s = AppStore()
                TestFault.steps = n
                await act(s)
                let whole = try #require(TestFault.steps) > 0
                TestFault.steps = nil
                let killed = Stored()
                try wholeLaunch(killed, "killed after step \(n)")
                if whole { seen = n; break }
                if swept.contains(killed) { continue }
                swept.append(killed)
                for m in 0... {
                    try killed.putBack(over: now)
                    TestFault.steps = m
                    _ = AppStore()
                    let through = try #require(TestFault.steps) > 0
                    TestFault.steps = nil
                    try wholeLaunch(Stored(), "killed after step \(n), the next launch after \(m)")
                    if through { break }  // it wasn't killed any more
                }
            }
            #expect(seen > 9, "steps: \(seen)")
            #expect(checked.count > 2, "undone, done and what is in between: \(checked.count)")
        }

        @Test("a switch killed after any step, then a new launch: finished or undone, both accounts whole",
              arguments: [("A", "B", false), ("A", "N", false), ("N", "A", false), ("N", "M", false), ("A", "B", true), ("A", "N", true)])
        func switchCutShort(from: String, to: String, afterUpdate: Bool) async throws {
            try await cutShort({
                guard afterUpdate else { return self.world(from, parked: [to]) }
                // `from` as an update finds it, a login from before ids, and `to` from the login page
                let s = self.world(to, parked: [from])
                _ = s
                try self.dropID(of: from)
                return AppStore()
            }, { s in
                if let id = Accounts.all()?.first?.id { s.switchAccount(to: id) }
            }, check: { s, note in
                let active = who(Login.active)
                #expect([from, to].contains(active))
                try checkAll(s, active: active, parked: Set([from, to]).subtracting([active]), note)
            })
        }

        /// `who`, parked, becomes the active one with a login and snapshot without an id, as an old version left them.
        private func dropID(of name: String) throws {
            let entry = try #require(Accounts.all()?.first { who($0.login) == name })
            #expect(Accounts.change(to: entry.login, keep: true))
            #expect(try #require(Login.active).with(id: nil).save())
            var data = Snapshot.load() ?? snapshot(name, id: nil)
            data.ownerID = nil
            data.save()
            defaults.set("legacy", forKey: Pref.settingsOwner)
        }

        @Test("adding an account killed after any step: it's there and empty, or it isn't; the other one is whole",
              arguments: [("A", "B", false), ("A", "N", true), ("N", "B", false), ("N", "M", false)])
        func addCutShort(from: String, to: String, legacy: Bool) async throws {
            let new = login(to)
            try await cutShort({ self.world(from, legacy: legacy) }, { s in _ = s.change(to: new, keep: true) }, check: { s, note in
                if who(Login.active) == to {
                    try check(s, active: to, parked: [from], new: [to], note)
                    #expect(try s.switchAccount(to: s.parked.at(0).id))
                    try check(s, active: from, parked: [to], note)
                } else {
                    try checkAll(s, active: from, parked: [], note)
                }
            })
        }

        @Test("the first account added and the phone dying before the settings' owner reached the disk: no account gets another's settings",
              arguments: [false, true])
        func ownerLost(legacy: Bool) async throws {
            let new = login("B")
            try await cutShort({ self.world("A", legacy: legacy) }, { s in
                _ = s.change(to: new, keep: true)
                self.defaults.removeObject(forKey: Pref.settingsOwner)
            }, check: { s, note in
                if who(Login.active) == "B" {
                    try check(s, active: "B", parked: ["A"], new: ["B"], note)
                    #expect(try s.switchAccount(to: s.parked.at(0).id))
                    try check(s, active: "A", parked: ["B"], note)
                } else {
                    try checkAll(s, active: "A", parked: [], note)
                }
            })
        }

        @Test("a change cut short that can't be finished yet: nobody is shown, the previous one's settings least of all; then it's finished")
        func unfinishable() async throws {
            let s = world("A", parked: ["B"]), list = try #require(Accounts.all())
            TestFault.steps = 6
            try s.switchAccount(to: s.parked.at(0).id)
            TestFault.steps = nil
            #expect(who(Login.active) == "B", "past the login")
            let after = try #require(Accounts.all())
            struct Unreadable: Encodable { var x = 1 }
            #expect(list.count == 1 && Keychain.save(Unreadable(), account: Accounts.key))
            let l = AppStore()
            #expect(!l.loggedIn && l.data.grades.isEmpty && l.parked.isEmpty && l.provider == nil)
            #expect(await !l.signedIn(testToken(user: "uj")) && who(Login.active) == "B")
            #expect(await !l.signedIn(testToken(access: "accB2", refresh: "refB2", user: "userB")) && !l.loggedIn, "nor B itself, over A's settings")
            #expect(Keychain.save(after, account: Accounts.key))
            try checkAll(launch(), active: "B", parked: ["A"], "readable again")
        }

        @Test("a change finished only when the same student logs in again: with its own settings and data")
        func finishedAtTheLogin() async throws {
            let s = world("A", parked: ["B"])
            TestFault.steps = 6
            try s.switchAccount(to: s.parked.at(0).id)
            TestFault.steps = nil
            let after = try #require(Accounts.all())
            struct Unreadable: Encodable { var x = 1 }
            #expect(Keychain.save(Unreadable(), account: Accounts.key))
            let l = AppStore()
            #expect(!l.loggedIn && Keychain.save(after, account: Accounts.key))
            #expect(await l.signedIn(testToken(access: "accB", refresh: "refB", user: "userB")))
            #expect(l.loggedIn && l.data.grades.map(\.id) == ["gB"] && Renames.shared.teachers == ["Tanár": "Tanár B"])
            #expect(l.parked.map { who($0.login) } == ["A"])
        }

        @Test("a parked snapshot that can't be moved back is still shown, and a sync keeps the student's own marks in it")
        func moveRefusedThenSynced() async throws {
            let s = world("A", parked: ["B"])
            let file = try Accounts.folder(s.parked.at(0).id).appendingPathComponent("snapshot.json")
            var text = try String(contentsOf: file, encoding: .utf8)
            text = text.replacingOccurrences(of: "{\"", with: "{\"starredMessageIDs\":[\"p1\"],\"", options: .anchored)
            try text.write(to: file, atomically: true, encoding: .utf8)
            TestFault.moves = true
            #expect(try s.switchAccount(to: s.parked.at(0).id))
            #expect(s.data.starredMessageIDs == ["p1"] && s.data.grades.map(\.id) == ["gB"], "from where it is")
            Stub.start(Self.answers)
            await s.refresh()
            #expect(s.error == nil && Snapshot.load()?.starredMessageIDs == ["p1"])
            TestFault.moves = false
            #expect(launch().data.starredMessageIDs == ["p1"])
        }

        @Test("a parked snapshot that can't be moved back stays whole for the next launch, and over leaving that account again")
        func moveRefused() throws {
            for leaves in [false, true] {
                let s = world("A", parked: ["B"])
                TestFault.moves = true
                #expect(try s.switchAccount(to: s.parked.at(0).id) && Snapshot.load() == nil)
                _ = launch()
                if leaves { #expect(try launch().switchAccount(to: #require(Accounts.all()).at(0).id)) }
                TestFault.moves = false
                try checkAll(launch(), active: leaves ? "A" : "B", parked: [leaves ? "B" : "A"], "leaves: \(leaves)")
            }
        }

        @Test("a logout killed after any step: the account is out or whole, the next one whole; nothing of the one that left stays",
              arguments: [("A", ["B"]), ("A", ["N"]), ("N", ["A"]), ("A", []), ("N", [])] as [(String, [String])])
        func logoutCutShort(active: String, parked: [String]) async throws {
            try await cutShort({ self.world(active, parked: parked) }, { s in s.logout() }, check: { s, note in
                if who(Login.active) == active { return try checkAll(s, active: active, parked: Set(parked), note) }
                if let next = parked.first { return try checkAll(s, active: next, parked: [], note) }
                #expect(!s.loggedIn && s.data.grades.isEmpty && Login.active == nil && Accounts.all()?.isEmpty == true, "\(note)")
                #expect(!FileManager.default.fileExists(atPath: Snapshot.file.path) && !FileManager.default.fileExists(atPath: Shared.widgetFile.path), "\(note)")
                #expect(settings() == [Pref.calendarID: "cal \(active)", Pref.calendarSource: "source \(active)"] as NSDictionary,
                        "\(note): Firka's calendar stays the one Settings can empty: \(settings())")
            })
        }

        // MARK: Refused

        enum Refusal: String, CaseIterable {
            case everyWrite, parkedWrite, loginWrites, deletes, disk
            var stopsLogout: Bool { self != .disk && self != .parkedWrite }
            func set(_ on: Bool) {
                switch self {
                case .everyWrite: TestFault.keychainWrites = on
                case .parkedWrite: TestFault.failingWrites = on ? [Accounts.key] : []
                case .loginWrites: TestFault.failingWrites = on ? [Token.account, NeptunSession.account] : []
                case .deletes: TestFault.failingDeletes = on ? [Token.account, NeptunSession.account] : []
                case .disk: TestFault.cacheWrites = on
                }
            }
        }

        @Test("a refused write leaves the active account as it was and says so, now and after a launch; then it works",
              arguments: Refusal.allCases, [("A", "B"), ("A", "N"), ("N", "A"), ("N", "M")])
        func refused(_ refusal: Refusal, _ pair: (String, String)) async throws {
            let (from, to) = pair, s = world(from, parked: [to]), marker = AppStore.account
            refusal.set(true)
            let done = try s.switchAccount(to: s.parked.at(0).id)
            refusal.set(false)
            if refusal == .deletes, from == "N", to == "A" {
                // neither login can go: the new one, which every launch would find, stands
                #expect(done)
                return try checkAll(launch(), active: to, parked: [from], "stands")
            }
            #expect(!done && s.error == AppStore.switchFailed && AppStore.account == marker)
            try check(s, active: from, parked: [to], "refused")
            #expect(who(s.signedInAs) == from && s.provider != nil)
            try check(launch(), active: from, parked: [to], "after a launch")
            #expect(try s.switchAccount(to: s.parked.at(0).id))
            try checkAll(s, active: to, parked: [from], "again")
        }

        @Test("a login that can't be kept adds nothing", arguments: Refusal.allCases)
        func addRefused(_ refusal: Refusal) async throws {
            let s = world("A")
            refusal.set(true)
            let done = await s.signedIn(neptun: neptunSession("N", cookies: ["rt": "N"]))
            refusal.set(false)
            #expect(!done && s.error == AppStore.notSaved)
            try checkAll(s, active: "A", parked: [], "refused")
        }

        @Test("a logout the Keychain refuses changes nothing: the active one's, a parked one's")
        func logoutRefused() throws {
            let s = world("A", parked: ["B"])
            TestFault.keychainWrites = true
            #expect(!s.logout() && s.error == AppStore.logoutFailed)
            #expect(try !s.logout(parked: s.parked.at(0).id) && s.error == AppStore.logoutFailed)
            TestFault.keychainWrites = false
            try checkAll(s, active: "A", parked: ["B"], "refused")
        }

        @Test("a list of parked accounts that can't be read is never written over, nor taken for an empty one")
        func unreadableList() async throws {
            let s = world("A")
            struct Newer: Encodable { var from = "a later version" }
            #expect(Keychain.save(Newer(), account: Accounts.key))
            #expect(Accounts.all() == nil)
            #expect(await !s.signedIn(testToken(user: "masik")))
            #expect(who(Login.active) == "A" && !Keychain.isMissing(account: Accounts.key))
            #expect(AppStore().data.grades.map(\.id) == ["gA"], "the active one goes on")
        }

        // MARK: Logging out

        @Test("logging out the active one brings the next forward, a parked one's leaves the rest, the last one's leads to the login page")
        func logouts() throws {
            let s = world("A", parked: ["N", "B"])
            #expect(s.logout())
            try check(s, active: "B", parked: ["N"], "the active one")
            #expect(try s.logout(parked: s.parked.at(0).id) && s.parked.isEmpty)
            try check(s, active: "B", parked: [], "a parked one")
            #expect(s.logout() && !s.loggedIn && Login.active == nil && s.provider == nil && s.data.grades.isEmpty)
            _ = launch()
            #expect((try? FileManager.default.contentsOfDirectory(atPath: Accounts.folder.path))?.isEmpty != false)
        }

        @Test("the next one, still on the list of parked ones because that couldn't be saved: not listed twice, and its logout is one")
        func logoutOfALeftover() throws {
            let s = world("A", parked: ["B"])
            TestFault.failingWrites = [Accounts.key]
            #expect(s.logout() && who(s.signedInAs) == "B" && s.parked.isEmpty)
            TestFault.failingWrites = []
            #expect(Accounts.all()?.count == 1, "the leftover")
            #expect(s.logout() && !s.loggedIn && Login.active == nil && Accounts.all()?.isEmpty == true)
            #expect(!launch().loggedIn)
        }

        // MARK: Logging in

        /// Each student's own answers, told apart by the token asked with.
        private nonisolated static func answers(_ r: URLRequest) -> Stub.Reply {
            let auth = r.value(forHTTPHeaderField: "authorization") ?? ""
            if r.url?.host?.hasSuffix("neptun.test") == true { return FakeNeptun().reply(r) }
            let who = auth.contains("accB") ? "B" : auth.contains("accA") ? "A" : "?"
            if FakeKreta.name(r) == "TanuloAdatlap" { return .init(body: #"{"Nev":"Diák \#(who)","IntezmenyNev":"Iskola \#(who)","Cimek":[],"Gondviselok":[]}"#) }
            var fake = FakeKreta()
            fake.grades = [gradeJSON("új\(who)", 4, 100)]
            fake.lessons = [lessonJSON("új\(who)", start: Date().startOfWeek.addingTimeInterval(9 * 3600))]
            return fake.reply(r)
        }

        @Test("another account is added clean and syncs; the first one is parked whole")
        func add() async throws {
            let s = world("A")
            Stub.start(Self.answers)
            #expect(await s.signedIn(testToken(access: "accB", refresh: "refB", user: "userB")))
            #expect(s.data.studentName == "Diák B" && s.data.grades.map(\.id) == ["újB"] && s.hiddenGrades.isEmpty)
            #expect(OwnMarks.shared.goals.isEmpty && defaults.object(forKey: Pref.calendarID) == nil, "A's calendar is A's")
            #expect(try s.switchAccount(to: s.parked.at(0).id))
            try check(s, active: "A", parked: ["B"], "back")
        }

        @Test("adding an account that is there renews its login: the active one, a parked one; never a second entry")
        func addAgain() async throws {
            let s = world("A", parked: ["B"]), b = try s.parked.at(0).id, a = try #require(s.signedInAs?.id), generation = s.accountGeneration
            #expect(await s.signedIn(testToken(access: "newA", refresh: "newrefA", user: "userA")))
            #expect(Token.load()?.accessToken == "newA" && Token.load()?.loginID == a && s.accountGeneration == generation)
            defaults.set(true, forKey: Pref.loginPostponed)  // the login ended it: as it was, to compare
            try check(launch(), active: "A", parked: ["B"], "the active one")
            #expect(await s.signedIn(testToken(access: "newB", refresh: "newrefB", user: "userB")))
            #expect(Token.load()?.accessToken == "newB" && Token.load()?.loginID == b && !s.loginPostponed)
            defaults.set(true, forKey: Pref.loginPostponed)
            try check(launch(), active: "B", parked: ["A"], "a parked one, with its data")
        }

        @Test("Neptun proves no student: a second login is another account; from the expired page it takes the expired one's place, clean, with Firka's calendar")
        func neptunAgain() async throws {
            let s = world("N", parked: ["A"])
            #expect(await s.signedIn(neptun: neptunSession("M", cookies: ["rt": "M"])))
            #expect(Set(s.parked.map { who($0.login) }) == ["A", "N"] && s.data.grades.isEmpty && s.data.university)
            #expect(await s.signedIn(neptun: neptunSession("M2", cookies: ["rt": "3"]), renewing: true))
            #expect(who(s.signedInAs) == "3" && Set(s.parked.map { who($0.login) }) == ["A", "N"], "M is gone")
            #expect(s.switchAccount(to: try #require(s.parked.first { who($0.login) == "N" }).id))
            #expect(await s.signedIn(neptun: neptunSession("M3", cookies: ["rt": "4"]), renewing: true))
            #expect(settings() == [Pref.calendarID: "cal N", Pref.calendarSource: "source N"] as NSDictionary, "\(settings())")
            var other = neptunSession("K", cookies: ["rt": "5"])
            other.institution.api = URL(string: "https://masik.neptun.test/api/")!
            #expect(await s.signedIn(neptun: other, renewing: true))
            #expect(s.parked.contains { who($0.login) == "4" }, "another university's is another account")
        }

        @Test("an expired parked login: its data, then the login page, which another account leads out of")
        func expired() async throws {
            let s = world("A", parked: ["B"]), b = try s.parked.at(0).id
            #expect(s.switchAccount(to: b))
            s.postponeLogin()
            var old = try #require(Snapshot.load())
            old.updated = Date().addingTimeInterval(-3600)
            old.save()
            defaults.set(false, forKey: Pref.loginPostponed)
            let t = launch()
            #expect(try t.switchAccount(to: t.parked.at(0).id))
            Stub.start { r in r.value(forHTTPHeaderField: "authorization")?.contains("accB") == true || r.form["refresh_token"] == "refB" ? .init(status: 401, body: "") : Self.answers(r) }
            #expect(t.switchAccount(to: b))
            #expect(t.data.grades.map(\.id) == ["gB"] && !t.needsReauth, "at once, what it had")
            await until(3) { t.needsReauth }
            #expect(t.needsReauth && t.label.title == "Diák B")
            #expect(try t.switchAccount(to: t.parked.at(0).id) && !t.needsReauth && who(t.signedInAs) == "A")
            #expect(t.switchAccount(to: b))
            await until(3) { t.needsReauth }
            #expect(await t.signedIn(testToken(access: "newaccB", refresh: "new", user: "userB")))
            #expect(!t.needsReauth && t.parked.count == 1 && Token.load()?.loginID == b)
        }

        // MARK: Under way

        /// `s`, A, with answers to A's requests held until `gate` opens.
        private func hold(_ gate: Gate, only: @escaping (URLRequest) -> Bool = { _ in true }) {
            Stub.start { r in
                var reply = Self.answers(r)
                if r.value(forHTTPHeaderField: "authorization")?.contains("accA") == true, only(r) { reply.until = { gate.isOpen } }
                return reply
            }
        }

        @Test("a sync, a week, a message and a file that cross a switch leave no trace, there or back at the first account",
              arguments: [false, true])
        func workCrossingASwitch(andBack: Bool) async throws {
            let s = world("A", parked: ["B"]), gate = Gate(), far = Date().startOfWeek.adding(days: 28)
            hold(gate)
            let file = Firka.Attachment(id: "kesei", name: "a.txt", url: URL(string: "https://x.e-kreta.hu/f/1")!)
            let work = [Task { await s.refresh() }, Task { _ = await s.lessons(week: far) }, Task { _ = try? await s.fullMessage("p9") },
                        Task { _ = try? await s.download(file) }]
            for part in ["TanuloAdatlap", "OrarendElemek", "uzenet", "/f/1"] { try await Stub.waitForRequest { FakeKreta.name($0) == part } }
            #expect(s.loading)
            #expect(try s.switchAccount(to: s.parked.at(0).id) && !s.loading)
            if andBack { #expect(try s.switchAccount(to: s.parked.at(0).id)) }
            gate.release()
            for t in work { await t.value }
            let name = andBack ? "A" : "B"
            try check(s, active: name, parked: [andBack ? "B" : "A"], "after it all came")
            #expect(!s.loadedWeeks.contains(far) && !FileManager.default.fileExists(atPath: Firka.Attachment.folder.appendingPathComponent("kesei").path))
            try checkAll(launch(), active: name, parked: [andBack ? "B" : "A"], "a launch later")
        }

        @Test("a background refresh that crosses a switch writes and says nothing", arguments: [false, true])
        func backgroundCrossingASwitch(andBack: Bool) async throws {
            let s = world("A", parked: ["B"]), gate = Gate()
            hold(gate)
            Notifier.sent = []
            let run = Task.detached { await Background.run(serverSends: { false }) }
            try await Stub.waitForRequest()
            #expect(try s.switchAccount(to: s.parked.at(0).id))
            if andBack { #expect(try s.switchAccount(to: s.parked.at(0).id)) }
            gate.release()
            #expect(await !run.value && Notifier.sent.isEmpty)
            try checkAll(s, active: andBack ? "A" : "B", parked: [andBack ? "B" : "A"], "after it came")
        }

        @Test("only the active account refreshes in the background; a change cut short is finished before it does")
        func backgroundAfterACut() async throws {
            let s = world("A", parked: ["B"])
            Stub.start(Self.answers)
            TestFault.steps = 6  // B's login is in, its settings aren't
            #expect(try !s.switchAccount(to: s.parked.at(0).id))
            TestFault.steps = nil
            #expect(who(Login.active) == "B" && defaults.string(forKey: Pref.settingsOwner) != Login.active?.id?.uuidString)
            #expect(await Background.run(serverSends: { false }))
            #expect(Snapshot.load()?.grades.map(\.id) == ["újB"] && settings() == had["B"])
            #expect(Stub.requests.allSatisfy { $0.value(forHTTPHeaderField: "authorization")?.contains("accA") != true }, "nothing for the parked one")
        }

        // MARK: Renewals: KRÉTA's refresh token works once

        private func expire(_ name: String) {
            guard case .kreta(var t)? = Login.active else { return }
            #expect(who(.kreta(t)) == name)
            t.expiry = Date().addingTimeInterval(-10)
            t.save()
        }
        private nonisolated static let tokenRequests = { @Sendable in Stub.requests.filter { $0.url?.path == "/connect/token" }.count }

        enum Then: CaseIterable { case stays, comesBack, comesBackAndAsks, logsOut }

        @Test("a renewal that ends after its account was parked is kept with that account, once, whatever comes meanwhile",
              arguments: Then.allCases, [false, true])
        func renewalCrossingASwitch(_ then: Then, legacy: Bool) async throws {
            var s = world("A", parked: ["B"])
            if legacy { try dropID(of: "B"); try dropID(of: "A") }
            expire("A")
            s = AppStore()
            let gate = Gate()
            Stub.start { r in
                guard r.url?.path == "/connect/token" else { return Self.answers(r) }
                #expect(r.form["refresh_token"] == "refA")
                return .init(body: grantJSON(access: "accA2", refresh: "refA2"), until: { gate.isOpen })
            }
            let old = Task { await s.refresh() }
            try await Stub.waitForRequest { $0.url?.path == "/connect/token" }
            #expect(try s.switchAccount(to: s.parked.at(0).id))
            let a = try #require(s.parked.first { who($0.login) == "A" }).id
            var again: Task<Void, Never>?
            switch then {
            case .stays: break
            case .comesBack: #expect(s.switchAccount(to: a))
            case .comesBackAndAsks:
                #expect(s.switchAccount(to: a))
                again = Task { await s.refresh() }  // its new client holds the same token
                try await Task.sleep(for: .milliseconds(100))
            case .logsOut: #expect(s.logout(parked: a))
            }
            gate.release()
            await old.value
            await again?.value
            #expect(Self.tokenRequests() == 1, "redeemed once")
            let kept = Accounts.stored(.kreta(testToken(access: "accA2", refresh: "refA2", user: "userA")).with(id: a))
            if then == .logsOut {
                #expect(kept == nil && who(Login.active) == "B" && Accounts.all()?.isEmpty == true)
            } else {
                guard case .kreta(let t)? = kept else { Issue.record("A's login is gone"); return }
                #expect(t.refreshToken == "refA2" && t.accessToken == "accA2" && t.loginID == a)
                #expect(who(Login.active) == (then == .stays ? "B" : "A") && Accounts.all()?.count == 1)
                if case .kreta(let b)? = then == .stays ? Login.active : Accounts.all()?.first?.login { #expect(b.refreshToken == "refB") }
            }
            if then == .comesBackAndAsks { #expect(s.data.grades.map(\.id) == ["újA"] && !s.needsReauth) }
        }

        @Test("work of a parked account that only now needs a renewal redeems the parked login's own token, and keeps the answer there")
        func renewalAfterParking() async throws {
            let s = world("A", parked: ["B"]), a = try #require(s.signedInAs?.id)
            Stub.start { r in r.url?.path == "/connect/token" ? .init(body: grantJSON(access: "accA2", refresh: "refA2")) : Self.answers(r) }
            guard case .kreta(let old)? = Login.active else { Issue.record("no active login"); return }
            #expect(try s.switchAccount(to: s.parked.at(0).id))
            _ = try await TokenRefresher.shared.fresh(old, force: true)
            let again = try await TokenRefresher.shared.fresh(old, force: true)  // a client that still holds the old one
            #expect(Stub.requests.filter { $0.url?.path == "/connect/token" }.map { $0.form["refresh_token"] } == ["refA"] && again.refreshToken == "refA2")
            guard case .kreta(let t)? = Accounts.all()?.first?.login else { Issue.record("no parked login"); return }
            #expect(t.refreshToken == "refA2" && t.loginID == a && who(Login.active) == "B")
        }

        @Test("a renewed token the Keychain refuses for a parked account is said, and the list stays")
        func parkedRenewalRefused() async throws {
            let s = world("A", parked: ["B"])
            guard case .kreta(let old)? = Login.active else { Issue.record("no active login"); return }
            #expect(try s.switchAccount(to: s.parked.at(0).id))
            Stub.start { r in r.url?.path == "/connect/token" ? .init(body: grantJSON(access: "accA2", refresh: "refA2")) : Self.answers(r) }
            TestFault.failingWrites = [Accounts.key]
            await #expect(throws: KretaError.storage) { _ = try await TokenRefresher.shared.fresh(old, force: true) }
            TestFault.failingWrites = []
            try check(s, active: "B", parked: ["A"], "refused")
        }

        @Test("Neptun: a renewal and the cookies of a late answer stay with the parked session")
        func neptunRenewalCrossingASwitch() async throws {
            let s = world("N", parked: ["A"]), n = try #require(s.signedInAs?.id), gate = Gate()
            guard case .neptun(var old)? = Login.active else { Issue.record("no active login"); return }
            old.accessToken = neptunJWT("régi", expires: Date().addingTimeInterval(5))
            old.save()
            let fresh = neptunJWT("friss", expires: Date().addingTimeInterval(600))
            Stub.start { r in
                r.url!.path.hasSuffix("GetNewTokens") ? .init(body: #"{"accessToken":"\#(fresh)"}"#, until: { gate.isOpen }, headers: ["Set-Cookie": "rt=N; Path=/"])
                    : .init(body: #"{"data":[]}"#, headers: ["Set-Cookie": "extra=1; Path=/"])
            }
            let work = Task { let _: [NeptunTerm] = try await NeptunProvider(session: old).client.get("TakenSubjects/Terms") }
            try await Stub.waitForRequest { $0.url!.path.hasSuffix("GetNewTokens") }
            #expect(try s.switchAccount(to: s.parked.at(0).id))
            gate.release()
            try await work.value
            guard case .neptun(let kept)? = Accounts.all()?.first?.login else { Issue.record("no session"); return }
            #expect(kept.accessToken == fresh && kept.cookies["extra"] == "1" && kept.loginID == n)
            #expect(NeptunSession.load() == nil && who(Login.active) == "A")
        }

        // MARK: Messages

        @Test("drafts wait with their account; one on its way says that it may have gone; one waiting for a renewal never leaves")
        func messages() async throws {
            let s = world("A", parked: ["B"]), outbox = Outbox.shared, b = try s.parked.at(0).id, gate = Gate()
            let anna = Recipient(id: 1, name: "Kovács Anna", kind: CimzettTipus(azonosito: 9, kod: "TANAR"))
            let posted = { @Sendable in Stub.requests.filter { $0.url?.path.hasSuffix("/kommunikacio/uzenetek") == true } }
            let isPost = { @Sendable (r: URLRequest) in r.url?.path.hasSuffix("/kommunikacio/uzenetek") == true }
            Stub.start { r in isPost(r) ? .init(body: "{}", until: { gate.isOpen }) : Self.answers(r) }
            outbox.edit("", MessageDraft(recipients: [anna], subject: "A", text: "A titka"), s.data)
            let sending = Task { await outbox.send("", s) }
            try await Stub.waitForRequest(where: isPost)
            #expect(s.switchAccount(to: b))
            #expect(outbox.drafts.isEmpty && outbox.entry("", s.data).draft == MessageDraft())
            outbox.edit("", MessageDraft(recipients: [], subject: "B", text: "B titka"), s.data)
            gate.release()
            #expect(await !sending.value)
            #expect(outbox.entry("", s.data).draft.text == "B titka")
            let a = try s.parked.at(0).id
            #expect(s.switchAccount(to: a))
            #expect(outbox.entry("", s.data).draft.text == "A titka" && outbox.entry("", s.data).unsure && !outbox.entry("", s.data).sending)
            #expect(posted().count == 1)

            expire("A")
            let t = AppStore(), renewed = Gate()
            Stub.start { r in r.url?.path == "/connect/token" ? .init(body: grantJSON(access: "accA2", refresh: "refA2"), until: { renewed.isOpen }) : Self.answers(r) }
            outbox.edit("", MessageDraft(recipients: [anna], subject: "A", text: "A második titka"), t.data)
            let second = Task { await outbox.send("", t) }
            try await Stub.waitForRequest { $0.url?.path == "/connect/token" }
            #expect(t.switchAccount(to: b))
            renewed.release()
            #expect(await !second.value && posted().isEmpty, "B is active: A's message doesn't leave")
            #expect(outbox.entry("", t.data).draft.text == "B titka")
            #expect(t.logout(parked: a) && t.logout() && outbox.drafts.isEmpty)
        }

        // MARK: Settings with a life of their own

        @Test("Meglepetésjegyek switched on under another account hides nothing an account had shown while it was off")
        func surprisesSwitchedMeanwhile() throws {
            let s = world("A", parked: ["B"]), b = try s.parked.at(0).id
            s.surpriseGrades = false
            var data = try #require(Snapshot.load())
            data.grades.append(grade("nyíltan", 4, on: Date()))
            data.save()
            #expect(s.switchAccount(to: b))
            s.surpriseGrades = true
            #expect(try s.switchAccount(to: s.parked.at(0).id))
            #expect(s.data.grades.count == 2 && s.hiddenGrades.isEmpty)
        }

        @Test("…nor when KRÉTA's last answer was empty: the grades it had are no new ones once the list is back")
        func surprisesSwitchedOverAnEmptyAnswer() throws {
            let s = world("A", parked: ["B"]), b = try s.parked.at(0).id
            s.surpriseGrades = false
            var data = try #require(Snapshot.load())
            (data.knownIDs, data.grades) = (["grades": ["r1", "r2"]], [])
            data.save()
            #expect(s.switchAccount(to: b))
            s.surpriseGrades = true
            #expect(try s.switchAccount(to: s.parked.at(0).id))
            s.data.grades = [grade("r1", 4, on: Date()), grade("r2", 5, on: Date()), grade("uj", 5, on: Date())]
            #expect(s.hiddenGrades.map(\.id) == ["uj"])
        }

        @Test("the server's late answer to the previous account's settings confirms nothing for this one, nor does the switch's own change count as a tap")
        func serverPushCrossingASwitch() async throws {
            let s = world("A", parked: ["B"]), gate = Gate(), base = URL(string: "https://push.test:8446")!
            for k in [Pref.serverTakeover, Pref.serverPause, Pref.serverUnsent, Pref.serverConflict] { defaults.removeObject(forKey: k) }
            defaults.set(5, forKey: Pref.serverVersion)
            defer { [Pref.serverVersion, Pref.serverClient].forEach(defaults.removeObject) }
            Stub.start { r in r.url?.host == "push.test" ? .init(status: 409, body: "", until: { gate.isOpen }) : Self.answers(r) }
            let save = Task { await ServerPush.sync(to: base) }
            try await Stub.waitForRequest { $0.url?.host == "push.test" }
            #expect(try s.switchAccount(to: s.parked.at(0).id))
            let before = settings()
            gate.release()
            await save.value
            #expect(settings() == before && ServerPush.confirmedAccount?.user == "B")
            #expect(defaults.integer(forKey: Pref.serverVersion) == 6, "counted on, not back")
            #expect(ServerPush.switched(on: true, base: base, reader: .init()) == nil && settings() == before, "Settings' switch seeing B's value")
        }

        // MARK: The update, a reinstall, a locked phone

        /// The login exactly as the versions before several accounts wrote it.
        private struct OldToken: Encodable {
            var loginID: UUID?, iss = "klik000000001", username = "userA", accessToken = "accA", refreshToken = "refA", idToken = "x.y.z"
            var expiry = Date(timeIntervalSinceReferenceDate: 900_000_000)
        }

        @Test("the update finds the same login, data and settings; nothing is rewritten but whose the settings are, nothing downloaded",
              arguments: [true, false])
        func update(withID: Bool) async throws {
            Stub.start { _ in .init(status: 503, body: "") }
            let id = withID ? UUID() : nil
            #expect(Keychain.save(OldToken(loginID: id), account: "kreta-token"))
            #expect(snapshot("A", id: id).save())
            let was = AppStore()
            mark(was, "A")
            was.data.writeWidgetData()
            defaults.removeObject(forKey: Pref.settingsOwner)
            defaults.set("régi", forKey: Pref.account)
            Accounts.reload()
            had["A"] = settings()
            let files = [Snapshot.file, Shared.widgetFile], before = try files.map { try Data(contentsOf: $0) }
            let s = AppStore()
            await s.refreshIfStale()
            try check(s, active: "A", parked: [], "the update")
            #expect(AppStore.account == "régi" && Stub.requests.isEmpty)
            #expect(try files.map { try Data(contentsOf: $0) } == before)
            #expect(Token.load()?.loginID == id && Token.load()?.refreshToken == "refA" && Keychain.isMissing(account: Accounts.key))
            #expect(await s.signedIn(testToken(access: "accB", refresh: "refB", user: "userB")))
            #expect(try s.switchAccount(to: s.parked.at(0).id))
            try check(s, active: "A", parked: ["B"], "and after its first change of account")
        }

        @Test("a reinstall forgets the parked logins too; while they can't go nobody is shown or let in")
        func reinstall() async throws {
            _ = world("A", parked: ["B", "N"])
            for k in [Pref.installed, Pref.account, Pref.lastBackgroundRun, Pref.settingsOwner] + Accounts.keys { defaults.removeObject(forKey: k) }
            TestFault.failingDeletes = [Accounts.key]
            let s = AppStore()
            #expect(!s.loggedIn && s.parked.isEmpty && s.data.grades.isEmpty)
            #expect(await !s.signedIn(testToken(user: "uj")) && !s.loggedIn && Token.load() == nil)
            TestFault.failingDeletes = []
            #expect(await s.signedIn(testToken(user: "uj")), "gone at the next try")
            #expect(s.parked.isEmpty && Accounts.all()?.isEmpty == true && defaults.bool(forKey: Pref.installed))
        }

        @Test("a launch before the first unlock touches nothing, a switch cut short included; unlocked, it's finished")
        func locked() throws {
            let s = world("A", parked: ["B"])
            TestFault.steps = 6
            try s.switchAccount(to: s.parked.at(0).id)
            TestFault.steps = nil
            let before = settings()
            TestFault.keychainLocked = true
            let l = AppStore()
            #expect(l.startedLocked && !l.loggedIn && l.parked.isEmpty && settings() == before)
            #expect(!l.switchAccount(to: UUID()))
            TestFault.keychainLocked = false
            try checkAll(AppStore(afterLocked: true), active: "B", parked: ["A"], "unlocked")
        }

        @Test("settings still unreadable after the unlock: no login is taken, or the account there would be parked without them")
        func unreadableSettings() async throws {
            _ = world("A", parked: ["B"])
            let before = Accounts.all()?.count
            for k in [Pref.installed, Pref.account, Pref.lastBackgroundRun, Pref.settingsOwner] + Accounts.keys { defaults.removeObject(forKey: k) }
            #expect(await !Background.run(serverSends: { false }), "nor does a background refresh make them look read")
            let s = AppStore(afterLocked: true)
            #expect(!s.loggedIn)
            #expect(await !s.signedIn(testToken(user: "uj")) && s.error == AppStore.notSaved)
            #expect(who(Login.active) == "A" && Accounts.all()?.count == before)
        }

        @Test("a login the Keychain lost: nobody's data is shown, the next parked one comes forward, or the login page")
        func lostLogin() throws {
            _ = world("A", parked: ["B"])
            Token.delete()
            try checkAll(launch(), active: "B", parked: [], "the next one")
            Token.delete()
            let s = launch()
            #expect(!s.loggedIn && s.data.grades.isEmpty)
        }

        @Test("moved to a new phone: the settings come with the backup, the logins don't; a new login is let in, with nothing of the old one's",
              arguments: ["A", "N"])
        func newPhone(_ old: String) async throws {
            _ = world(old, parked: ["B"])
            Token.delete()
            NeptunSession.delete()
            Keychain.delete(account: Accounts.key)
            let s = launch()
            #expect(!s.loggedIn && s.data.grades.isEmpty && Snapshot.load() == nil)
            #expect(await s.signedIn(testToken(user: "uj")) && s.loggedIn && s.error != AppStore.notSaved)
            #expect(who(Login.active) == "j" && s.parked.isEmpty && s.data.grades.isEmpty && s.seenGrades == nil)
            // as after a logout, Firka's calendar is all that stays
            #expect(Set(settings().allKeys as? [String] ?? []).isSubset(of: [Pref.calendarID, Pref.calendarSource]), "\(settings())")
        }

        // MARK: KRÉTA's login page

        @Test("the known user and school go into KRÉTA's login page, whatever is in them, and nowhere else; never a password, never half of it")
        func loginPage() async throws {
            let user = #"o'k"</script>\u0022${1}"#, school = "Szent \"László\" Gimnázium\n\u{2028}é"
            var token = testToken(user: user)
            token.iss = "klik1"
            let fill = try #require(LoginPrefill(.kreta(token), school: school))
            let ids = ["UserName", "InstituteCode", "instituteSelector"]
            let fields = ids.map { "<input id='\($0)'>" }.joined() + "<input id='Password' type='password'>"
            var loaded = 0
            // the login sheet's own: it fills the page in as it finishes loading
            let page = LoginWebView.Coordinator(state: "s", prefill: fill, onLoaded: { loaded += 1 }, onFailed: { _ in }, onCode: { _ in })
            let web = WKWebView()
            web.navigationDelegate = page
            func filled(_ fields: String, at address: String = "https://idp.e-kreta.hu/Account/Login") async throws -> [String] {
                let before = loaded
                web.loadHTMLString("<html><body><form>\(fields)</form></body></html>", baseURL: URL(string: address))
                await until(10) { loaded > before }
                #expect(loaded == before + 1)
                return try await web.callAsyncJavaScript("return Array.from(document.querySelectorAll('input')).map(e => e.value)",
                                                         contentWorld: .page) as? [String] ?? []  // asked after it: answered after it
            }
            #expect(try await filled(fields) == [user, "klik1", school.replacingOccurrences(of: "\n", with: ""), ""])
            for other in ["https://idp.e-kreta.hu.evil.test/", "http://idp.e-kreta.hu/", "https://klik1.e-kreta.hu/", "https://idp.e-kreta.hu:8443/"] {
                #expect(try await filled(fields, at: other) == ["", "", "", ""], "\(other)")
            }
            #expect(try await filled("<input id='UserName'><input id='InstituteCode'>") == ["", ""], "the page has changed")
            #expect(try await filled(fields.replacingOccurrences(of: "id='UserName'", with: "id='UserName' type='password'")) == ["", "", "", ""])
            #expect(try await filled(fields.replacingOccurrences(of: "id='UserName'", with: "id='UserName' value='más'")) == ["más", "", "", ""], "typed already")
            #expect(LoginPrefill(login("N"), school: "x") == nil && LoginPrefill(nil, school: "x") == nil && LoginPrefill(.kreta(token), school: nil) == nil)
        }
    }
}
