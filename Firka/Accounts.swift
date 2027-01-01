import SwiftUI
import UserNotifications

// Several accounts: one is active, the others are parked. The app knows only the active one; all of this file is how
// another takes its place without one student's data ever standing next to another's login.
//
// Where an account is:
// - Active: its login in the Keychain ("kreta-token" or "neptun"), its data in Snapshot.file, its settings in UserDefaults.
//   `Pref.settingsOwner` says whose those settings are, as `Snapshot.ownerID` does of the snapshot.
// - Parked: its login, name and school in one Keychain item ("parked", the whole list), its snapshot and settings in
//   Application Support/accounts/<id>, protected as the snapshot is.
//
// The login in the active place is the truth of who is active; everything else follows it. A change (`Accounts.change`):
//   1. the active account's settings and snapshot are copied to its folder
//   2. its login joins the parked list, where the next one's still is: both are whole now, whatever happens
//   3. the widget's file goes
//   4. the next login takes the active place: a single Keychain write, and the change itself
//   5. `finish`: the snapshot moves in, attachments, cookies and delivered notifications go, the settings are replaced,
//      the next one's parked login goes (its folder's settings only at a later launch, when iOS has surely saved the new ones)
// Refused in 1–4 (disk full, Keychain): taken back, the active account is as it was. Killed in 1–4: nothing has changed, the
// next launch drops the copies. Killed in 5: the next launch does all of 5 again, from the folder. A logout skips 1 and 2.
//
// Whose is what:
// - The account's: `Accounts.keys`; seen grades only with Meglepetésjegyek on (off, all are seen, as switching it on takes
//   it); the snapshot; the unsent messages (Outbox, in memory).
// - The device's: demo, surpriseGrades, liveActivity, timetableMonth, rounding, notification kinds, tutorial, startTab,
//   personalization, lastBackgroundRun, installed. serverClient is this installation's. serverVersion, calendarPeriod and
//   calendarRun only count up: parked, they would go back, and an old save or refresh would look like the newest one.
// - New at every change: Pref.account, which ends what is under way (syncs, weeks, messages, exports, background refreshes).
// - Dropped: downloaded attachments (downloaded again), delivered notifications (their links are the previous account's),
//   KRÉTA's cookies, the Live Activity, a tapped "Visszavonás", this session's revealed grades and weeks.
// - Never held: iOS's response cache is off (FirkaApp); login pages keep nothing.
// - The widget's file: always the active account's.

/// A login as the Keychain has it.
enum Login: Codable {
    case kreta(Token), neptun(NeptunSession)

    /// The signed-in one. With both there (a change cut short, an old leftover) KRÉTA's counts.
    static var active: Login? { Token.load().map(Login.kreta) ?? NeptunSession.load().map(Login.neptun) }
    /// A login is there but can't be read yet: before the phone's first unlock.
    static var isLocked: Bool { Token.isLocked || NeptunSession.isLocked || Keychain.isLocked(account: Accounts.key) }

    var id: UUID? {
        switch self {
        case .kreta(let t): t.loginID
        case .neptun(let s): s.loginID
        }
    }
    func with(id: UUID?) -> Login {
        switch self {
        case .kreta(var t): t.loginID = id; return .kreta(t)
        case .neptun(var s): s.loginID = id; return .neptun(s)
        }
    }
    func save() -> Bool {
        switch self {
        case .kreta(let t): t.save()
        case .neptun(let s): s.save()
        }
    }

    /// The same login, perhaps renewed since: by its id, or (one from before ids got one when it was parked) by the grant it holds.
    func isSame(as other: Login) -> Bool {
        switch (self, other) {
        case (.kreta(let a), .kreta(let b)):
            a.iss == b.iss && a.username == b.username && (a.loginID == b.loginID || a.refreshToken == b.refreshToken)
        case (.neptun(let a), .neptun(let b)):
            a.institution == b.institution && (a.loginID == b.loginID || a.accessToken == b.accessToken)
        default: false
        }
    }
    /// The same student: KRÉTA's user of a school. Neptun gives no verified user id: only the very same login is.
    func isAccount(of other: Login) -> Bool {
        if case .kreta(let a) = self, case .kreta(let b) = other { return !a.username.isEmpty && a.iss == b.iss && a.username == b.username }
        return isSame(as: other)
    }

    var provider: SchoolProvider {
        #if DEBUG
        if let demoProvider { return demoProvider }
        #endif
        return switch self {
        case .kreta(let t): KretaProvider(token: t)
        case .neptun(let s): NeptunProvider(session: s)
        }
    }
}

enum Accounts {
    struct Parked: Codable, Identifiable {
        var id: UUID
        var login: Login
        /// For the list of accounts, which doesn't open their data.
        var name: String
        var school: String?

        var label: AccountLabel { AccountLabel(name: name, school: school, login: login) }
    }

    /// The parked logins' Keychain item: one, so that every change of the list is a single write.
    static let key = "parked"

    /// The account's settings; every other one is the device's (see the top).
    static let keys = [Pref.seenGrades, Pref.hiddenLessons, Pref.renameSubjects, Pref.renameTeachers, Pref.goals, Pref.doneHomework, Pref.recapOpened,
                       Pref.loginPostponed, Pref.serverPush, Pref.serverAccount, Pref.serverTakeover, Pref.serverTakeoverBasis, Pref.serverTakeoverVersion,
                       Pref.serverTakeoverPrefs, Pref.serverConflict, Pref.serverPause, Pref.serverUnsent,
                       Pref.calendarSync, Pref.calendarID, Pref.calendarSource, Pref.calendarAuto]

    /// nil: there is a list, but it can't be read now. It isn't an empty one: nothing may be written over it.
    static func all() -> [Parked]? {
        Keychain.load([Parked].self, account: key) ?? (Keychain.isMissing(account: key) ? [] : nil)
    }

    /// The parked ones without the active one, which stays on the list when that can't be saved after a change (see `finish`).
    static func others() -> [Parked]? {
        let active = Login.active
        return all()?.filter { p in active.map { !p.login.isAccount(of: $0) } ?? true }
    }

    static var folder: URL { FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("accounts") }
    static func folder(_ id: UUID) -> URL { folder.appendingPathComponent(id.uuidString) }
    private static func snapshotFile(_ id: UUID) -> URL { folder(id).appendingPathComponent("snapshot.json") }
    private static func settingsFile(_ id: UUID) -> URL { folder(id).appendingPathComponent("settings.plist") }
    private static func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }
    private static func remove(_ url: URL) { try? FileManager.default.removeItem(at: url) }
    /// The active account's copy, not needed or not to be kept; but not its only snapshot, which couldn't be moved back yet.
    private static func dropCopy(_ id: UUID) {
        if Snapshot.load() != nil || !exists(snapshotFile(id)) { remove(folder(id)) }
    }

    /// The active account's data where it was parked: it couldn't be moved back yet.
    static var unmoved: Snapshot? { Login.active?.id.flatMap { Snapshot.load(from: snapshotFile($0)) } }

    // MARK: A login's renewal

    /// `login` as it's kept now (another client may have renewed it), wherever its account is: active or parked.
    static func stored(_ login: Login) -> Login? {
        let active = { Login.active.flatMap { $0.isSame(as: login) ? $0 : nil } }
        // asked off the main actor too: one that comes back between the two looks is active before it leaves the list
        return active() ?? all()?.first { $0.login.isSame(as: login) }?.login ?? active()
    }

    /// A renewed login in its own account's place, active or parked, never another's. KRÉTA's refresh token works once, so an
    /// answer that comes after its account was parked is kept there. On the main actor, as every change of the list.
    static func keep(_ login: Login) -> Bool {
        let isActive = Login.active?.isSame(as: login) == true
        if var list = all(), let i = list.firstIndex(where: { $0.login.isSame(as: login) }) {
            list[i].login = login
            let saved = save(list)
            if !isActive { return saved }
        }
        return isActive && login.save()
    }

    // MARK: The change

    /// Whose the settings are: an account's id, or one of these.
    private enum Owner {
        /// A login from before ids.
        static let legacy = "legacy"
        static let nobody = "nobody"
        /// A logout of the last account was asked for: finished at the next launch if it's cut short.
        static let leaving = "leaving"
        /// Being replaced: a mix, nobody's.
        static let halfway = "halfway"

        static func of(_ login: Login?) -> String { login.map { $0.id?.uuidString ?? legacy } ?? nobody }
    }
    private static var owner: String? {
        get { UserDefaults.standard.string(forKey: Pref.settingsOwner) }
        set { UserDefaults.standard.set(newValue, forKey: Pref.settingsOwner) }
    }

    /// The one way the active account changes: see the top.
    /// - next: with an id; nil: nobody, the last account's logout.
    /// - keep: the present one is parked; else its login goes, and its data with it.
    /// - Returns: false: refused, and the active account is as it was.
    @MainActor static func change(to next: Login?, keep: Bool) -> Bool {
        do { return try changed(to: next, keep: keep) } catch { return false }  // thrown only by the tests' `step`
    }

    @MainActor private static func changed(to next: Login?, keep: Bool) throws -> Bool {
        // the settings can't be read (a process begun before the first unlock) or the last install's logins are still there
        guard UserDefaults.standard.object(forKey: Pref.installed) != nil, let before = all() else { return false }
        let active = Login.active, whose = owner
        if whose == nil { owner = Owner.of(active) }
        try step()
        var copied: UUID?
        // a leftover of the one logging out: `finish` would take it for the next one
        if !keep, let active, before.contains(where: { $0.login.isAccount(of: active) }) {
            guard save(before.filter { !$0.login.isAccount(of: active) }) else { return false }
        }
        if keep, let active {
            let id = active.id ?? UUID()
            guard copyOut(to: id) else { dropCopy(id); return false }
            copied = id
            try step()
            let data = Snapshot.load()
            var list = before.filter { !$0.login.isAccount(of: active) }
            // in the next one's place: the list the student sees keeps its order
            list.insert(Parked(id: id, login: active.with(id: id), name: data?.studentName ?? "", school: data?.schoolName),
                        at: list.firstIndex { $0.id == next?.id } ?? 0)
            guard save(list) else { dropCopy(id); return false }
            try step()
        }
        remove(Shared.widgetFile)
        if next == nil { owner = Owner.leaving }
        UserDefaults.standard.synchronize()
        try step()
        guard try put(next) else {
            if next == nil { owner = whose }
            if let copied {
                _ = save(before)
                dropCopy(copied)
            }
            Snapshot.load()?.writeWidgetData()
            return false
        }
        try step()
        try finish()
        return isSettled
    }

    /// `next` in the active place. A KRÉTA login counts before a Neptun one, so one write (or one deletion) decides whichever
    /// way it goes. false: as it was.
    private static func put(_ next: Login?) throws -> Bool {
        let (kreta, neptun) = (Token.load(), NeptunSession.load())
        let done = switch next {
        case .kreta(let t): try t.save() && step() && NeptunSession.delete()
        case .neptun(let s): try s.save() && step() && Token.delete()
        case nil: try NeptunSession.delete() && step() && Token.delete()
        }
        if done { return true }
        _ = kreta.map { $0.save() } ?? Token.delete()
        _ = neptun.map { $0.save() } ?? NeptunSession.delete()
        // what can't be taken back either stands: it's what every launch would find
        return next != nil && Login.active?.id == next?.id
    }

    /// The active account's settings and snapshot into a folder of its own; what isn't its own (`Snapshot.load`) doesn't go along.
    private static func copyOut(to id: UUID) -> Bool {
        var settings: [String: Any] = [:]
        for k in keys { settings[k] = UserDefaults.standard.object(forKey: k) }
        if !Pref.on(Pref.surpriseGrades) { settings[Pref.seenGrades] = nil }
        dropCopy(id)
        do {
            if var data = Snapshot.load() {
                data.ownerID = id
                try FileManager.default.createDirectory(at: folder(id), withIntermediateDirectories: true)
                try data.write(to: snapshotFile(id))
            }
            return write(settings, to: id)
        } catch {
            log.error("parking the data failed: \(logSummary(error), privacy: .public)")
            return false
        }
    }

    private static func write(_ settings: [String: Any], to id: UUID) -> Bool {
        do {
            if TestFault.cacheWrites { throw CocoaError(.fileWriteOutOfSpace) }
            try FileManager.default.createDirectory(at: folder(id), withIntermediateDirectories: true)
            try PropertyListSerialization.data(fromPropertyList: settings, format: .binary, options: 0)
                .write(to: settingsFile(id), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            return true
        } catch {
            log.error("parking the settings failed: \(logSummary(error), privacy: .public)")
            return false
        }
    }

    private static func save(_ list: [Parked]) -> Bool { Keychain.save(list, account: key) }

    // MARK: Everything stored follows the active login

    /// At every launch and before a background refresh: ends what a kill cut short, and otherwise finds nothing to do.
    /// - Returns: whether the data and settings in place are the active login's.
    @MainActor @discardableResult static func settle() -> Bool {
        try? finish()
        return isSettled
    }
    private static var isSettled: Bool { owner == Owner.of(Login.active) || owner == nil && all() != nil }

    /// May be cut short anywhere and done again: whatever isn't the active login's by its owner is replaced, whole.
    @MainActor private static func finish() throws {
        let defaults = UserDefaults.standard
        // what can't be read isn't missing: nothing is concluded from it
        guard defaults.object(forKey: Pref.installed) != nil, let list = all(),
              Token.load() != nil || Keychain.isMissing(account: Token.account),
              NeptunSession.load() != nil || Keychain.isMissing(account: NeptunSession.account) else { return }
        if owner == Owner.leaving, try !put(nil) { owner = Owner.of(Login.active) }
        if Login.active == nil, let next = list.first { _ = try put(next.login) }
        if Token.load() != nil, NeptunSession.load() != nil { NeptunSession.delete() }

        let login = Login.active, id = login?.id, mine = Owner.of(login)
        var whose = owner
        // the first change ever, and the phone died before the owner reached the disk: the settings are the parked one's
        if whose == nil, let login, !list.isEmpty, !list.contains(where: { $0.login.isAccount(of: login) }) { whose = Owner.halfway }
        // someone's settings and no login (a new phone gets them from the backup, not the Keychain's logins): they're
        // cleared like after a logout, or no login would ever be let in
        if login != nil || (whose != nil && whose != Owner.nobody) {
            // no owner yet: the update that brought it, with one account as ever
            if let id, exists(snapshotFile(id)), Snapshot.load() == nil {
                Snapshot.delete()
                do {
                    if TestFault.moves { throw CocoaError(.fileWriteUnknown) }
                    try FileManager.default.moveItem(at: snapshotFile(id), to: Snapshot.file)
                } catch {
                    log.error("bringing the data back failed: \(logSummary(error), privacy: .public)")  // it stays for the next launch
                }
            }
            if whose == nil { owner = mine } else if whose != mine {
                if login == nil || Snapshot.load() == nil { Snapshot.delete() }
                remove(Shared.widgetFile)
                try step()
                remove(Attachment.folder)
                HTTPCookieStorage.shared.removeCookies(since: .distantPast)
                UNUserNotificationCenter.current().removeAllDeliveredNotifications()
                try step()
                try replaceSettings(id: id, whose: whose)
                try step()
            }
        }
        // gone while the account changed, or a write that failed before
        if login != nil, !exists(Shared.widgetFile) { Snapshot.load()?.writeWidgetData() }
        try step()
        let rest = list.filter { p in login.map { !p.login.isAccount(of: $0) } ?? true }
        if rest.count < list.count { _ = save(rest) }
        try step()
        let known = Set(rest.map(\.id.uuidString))
        for name in (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [] where !known.contains(name) {
            // the settings just put in place may not have reached the disk
            if name == mine, whose != mine { continue }
            if name == mine, let id { dropCopy(id) } else { remove(folder.appendingPathComponent(name)) }
        }
    }

    @MainActor private static func replaceSettings(id: UUID?, whose: String?) throws {
        let defaults = UserDefaults.standard
        var settings: [String: Any] = [:]
        if let id, let saved = try? Data(contentsOf: settingsFile(id)) {
            settings = (try? PropertyListSerialization.propertyList(from: saved, format: nil)) as? [String: Any] ?? [:]
        }
        // after the last account's logout Firka's calendar stays, and Settings can still empty it, for whoever comes next
        let left = id == nil || whose == Owner.nobody ? [Pref.calendarID, Pref.calendarSource] : []
        if whose != Owner.leaving, whose != Owner.nobody { owner = Owner.halfway }
        for k in keys where settings[k] != nil || !left.contains(k) { defaults.set(settings[k], forKey: k) }
        try step()
        owner = Login.active.map { Owner.of($0) }
        AppStore.newAccount()
        defaults.synchronize()
        reload()
    }

    /// The settings held in memory, as saved. Only what differs is set: setting saves.
    static func reload() {
        HiddenLessons.shared.reload()
        Renames.shared.reload()
        OwnMarks.shared.reload()
    }

    // MARK: Without a change

    /// A parked account's logout. false: the Keychain refused, it stays.
    @MainActor static func forget(_ id: UUID) -> Bool {
        guard let list = all(), save(list.filter { $0.id != id }) else { return false }
        remove(folder(id))
        return true
    }

    /// A new login of an expired Neptun account takes its place, clean (nothing proves it's the same student), but Firka's
    /// calendar on the phone goes on being Firka's.
    static func handCalendar(to id: UUID) {
        _ = write([Pref.calendarID, Pref.calendarSource].reduce(into: [:]) { $0[$1] = UserDefaults.standard.object(forKey: $1) }, to: id)
    }

    /// Tests cut a change short here, as the app being killed would.
    @discardableResult private static func step() throws -> Bool {
        #if DEBUG
        guard let left = TestFault.steps else { return true }
        guard left > 0 else { throw CancellationError() }
        TestFault.steps = left - 1
        #endif
        return true
    }

    #if DEBUG
    /// A demo starts from nothing.
    static func forgetAll() {
        Token.delete()
        NeptunSession.delete()
        Keychain.delete(account: key)
        remove(folder)
        owner = nil
    }
    #endif
}

/// How the lists and questions name an account: Neptun gives no name, so there it's the university.
struct AccountLabel: Equatable {
    var title: String
    var detail: String?

    init(name: String, school: String?, login: Login?) {
        let known: String? = switch login {
        case .kreta(let t): t.username  // before its first sync
        case .neptun(let s): school ?? s.institution.name
        case nil: school
        }
        title = name.nilIfEmpty ?? known ?? "Fiók"
        detail = school == title ? nil : school
    }
    var full: String { [title, detail].compactMap { $0 }.joined(separator: ", ") }
}

// MARK: - Screens

/// iOS's label; at the accessibility text sizes as the rows under it (`RowLabel`): beside its symbol the word was cut on a small phone.
private struct AddAccountLabel: View {
    private let title = "Fiók hozzáadása", symbol = "person.badge.plus"
    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        if type.isAccessibilitySize {
            (AnyLayout.beside(type)) {
                Image(systemName: symbol).foregroundStyle(Color.primary)
                RowTitle(title) { theme.style.row == nil ? $0.font(.body) : $0 }
            }
        } else {
            Label(title, systemImage: symbol)
        }
    }
}

/// Egyebek's top: the active account, the parked ones below it, and adding another. With one it's the name and school, as ever.
struct AccountsSection: View {
    @Environment(AppStore.self) private var store
    @State private var adding = false
    @State private var leaving: Accounts.Parked?
    @State private var failure: String?

    var body: some View {
        let label = store.label
        Section {
            if store.parked.isEmpty {
                AccountName(label: label)
            } else {
                HStack {
                    AccountName(label: label)
                    Spacer()
                    Image(systemName: "checkmark").foregroundStyle(Color.accent).accessibilityHidden(true)
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isSelected)
                .accessibilityIdentifier("activeAccount")
            }
            ForEach(store.parked) { account in
                Button { if !store.switchAccount(to: account.id) { fail() } } label: {
                    AccountName(label: account.label).frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityHint("Átvált erre a fiókra.")
                .accessibilityIdentifier("accountRow")
                .swipeActions {
                    Button("Kijelentkezés") { leaving = account }.tint(.red)  // not destructive: the row stays until it's confirmed
                }
            }
            Button { adding = true } label: { AddAccountLabel() }
                .accentAction()
                .accessibilityIdentifier("addAccount")
                // on this row, always there: on the section they would be every row's
                .sheet(isPresented: $adding) {
                    NavigationStack {
                        LoginScreen(adding: true)
                            .navigationTitle("Fiók hozzáadása")
                            .navigationBarTitleDisplayMode(.inline)
                            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Mégse") { adding = false } } }
                    }
                }
                .confirmsLogout(Binding(get: { leaving != nil }, set: { if !$0 { leaving = nil } }), of: leaving?.label) { [leaving] in
                    if let leaving, !store.logout(parked: leaving.id) { fail() }
                }
                .alert(failure ?? "", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) { Button("OK", role: .cancel) {} }
        }
    }

    /// Said here, not on Home too.
    private func fail() { (failure, store.error) = (store.error, nil) }
}

private struct AccountName: View {
    let label: AccountLabel

    var body: some View {
        VStack(alignment: .leading) {
            Text(label.title).font(.headline)
            if let s = label.detail { Text(s).font(.caption).foregroundStyle(.second) }
        }
    }
}
