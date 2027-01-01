import SwiftUI
import BackgroundTasks

/// Foreground and background downloads can finish out of order in the same app process.
@MainActor enum SyncOrder {
    static var next = 0
    static var committed = 0
    static func begin() -> Int { next += 1; return next }
    static func accepts(_ order: Int) -> Bool { order > committed }
    static func commit(_ order: Int) { committed = order }
}

@MainActor @Observable
final class AppStore {
    /// The saved file as it was last looked at (`Snapshot.stamp`), before `data` reads it at a launch.
    @ObservationIgnored private var seenFile = Snapshot.stamp
    var data = Snapshot.load() ?? Snapshot() {
        didSet {
            if data.lessons != oldValue.lessons { timetableRevision += 1 }
            if data.grades != oldValue.grades || data.classAverages != oldValue.classAverages { madeGradesPage = nil }
        }
    }
    var loggedIn: Bool
    var needsReauth = false
    /// The expired login's page was put off ("Később"): what the app does by itself doesn't bring it back, also after
    /// a relaunch; a refresh the student asks for and Home's line do.
    private(set) var loginPostponed = UserDefaults.standard.bool(forKey: Pref.loginPostponed) {
        didSet { UserDefaults.standard.set(loginPostponed, forKey: Pref.loginPostponed) }
    }
    func postponeLogin() {
        needsReauth = false
        loginPostponed = true
        sayLoginExpired()
    }
    /// As a failed sync: Home says why, every list that it is from before.
    private func sayLoginExpired() { (error, syncFailure) = (Self.loginExpired, Self.loginExpired) }
    private func loginRefused(asked: Bool) { if loginPostponed && !asked { sayLoginExpired() } else { needsReauth = true } }
    var loading = false
    var error: String?
    /// This session's downloaded weeks; emptied by a sync (or another account), which starts the search past a break over.
    private var weeks: [Date: [Lesson]] = [:] { didSet { timetableRevision += 1; if weeks.isEmpty { weeksCleared += 1; aheadSearch = nil } } }
    /// The newest request per week (a late answer is older).
    @ObservationIgnored private var weekAsked: [Date: Int] = [:]
    @ObservationIgnored private var weeksCleared = 0
    private var appliedOrder = SyncOrder.committed
    private var refreshing: SchoolProvider?
    /// Internal: tests plug in their own.
    var provider: SchoolProvider?

    func markMessageRead(_ id: String) {
        guard data.messageList.contains(where: { $0.id == id && $0.unread }),
              data.readMessageIDs?.contains(id) != true else { return }
        data.readMessageIDs = (data.readMessageIDs ?? []).union([id])
        saveMessageState()
    }

    func toggleMessageStar(_ id: String) {
        guard data.messageList.contains(where: { $0.id == id }) else { return }
        var stars = data.starredMessageIDs ?? []
        if stars.remove(id) == nil { stars.insert(id) }
        data.starredMessageIDs = stars
        saveMessageState()
    }

    private func saveMessageState() {
        var disk = ownFile ?? Snapshot.load() ?? data
        disk.keepBodies(from: data)
        write(disk, widget: false)
    }

    /// The store's own writing of the saved file: nothing to read back at the next return to the app, unless what it was
    /// written over (a background sync's) hasn't been seen here.
    @discardableResult private func write(_ snapshot: Snapshot, widget: Bool = true) -> Bool {
        let seen = Snapshot.stamp == seenFile
        guard snapshot.save(widget: widget) else { return false }
        let file = Snapshot.stamp
        if seen { seenFile = file }
        written = file.map { ($0, snapshot) }
        return true
    }
    /// What the store last wrote, and which writing of the file that was.
    @ObservationIgnored private var written: (file: String, data: Snapshot)?
    /// What the saved file holds, without reading it, while it is that one.
    private var ownFile: Snapshot? { written.flatMap { $0.file == Snapshot.stamp ? $0.data : nil } }

    /// A teacher message's full text, downloaded once and cached; nil when there's nothing to download.
    func fullMessage(_ id: String) async throws -> String? {
        if let body = data.messageBodies?[id] { return body }
        guard let provider else { return nil }
        let account = Self.account
        do {
            guard let body = try await provider.fullMessage(id) else { return nil }
            guard Self.account == account else { throw CancellationError() }  // logged out or switched meanwhile
            data.messageBodies = (data.messageBodies ?? [:]).merging([id: body]) { $1 }
            saveMessageState()
            return body
        } catch {
            log.error("message \(id, privacy: .private) failed: \(logSummary(error), privacy: .public)")
            reauthIfExpired(error, account: account)
            throw error
        }
    }
    /// Search's index: counts every change of the known lessons (a sync's, a week's own download), one of the same size too.
    private(set) var timetableRevision = 0
    /// The last sync failed as a whole: not a week downloaded on its own, nor a cache that couldn't be saved.
    var syncFailed: Bool { syncFailure != nil }
    /// That failure's message, to clear it (and only it) once a newer sync succeeds, a background one too.
    private var syncFailure: String?

    /// New with every account change: the screens start over (MainTabs' id), keeping no previous student's page.
    private(set) var accountGeneration = 0
    var isDemo: Bool { UserDefaults.standard.bool(forKey: Pref.demo) }

    var rounding = Rounding.load() { didSet { rounding.save() } }

    // MARK: Surprise grades
    // New grades stay hidden (also from averages) until their card is flipped on the home screen.

    var surpriseGrades = Pref.on(Pref.surpriseGrades) {
        didSet {
            UserDefaults.standard.set(surpriseGrades, forKey: Pref.surpriseGrades)
            madeGradesPage = nil
            // only grades from now on are surprises; none loaded yet: the first download is the baseline
            if surpriseGrades { seenGrades = data.loadedHistory.contains("grades") ? data.usableIDs("grades", data.grades) : nil }
        }
    }

    /// Grade UIDs already seen. nil until the first sync, which is seeded silently.
    var seenGrades = (UserDefaults.standard.array(forKey: Pref.seenGrades) as? [String]).map(Set.init) {
        didSet { UserDefaults.standard.set(seenGrades.map(Array.init), forKey: Pref.seenGrades); madeGradesPage = nil }
    }

    var hiddenGrades: [Grade] { Self.surprises(data.grades, seen: seenGrades, on: surpriseGrades) }

    /// Grades still to flip, oldest first; none before the first sync (`seen` is nil).
    nonisolated static func surprises(_ grades: [Grade], seen: Set<String>?, on: Bool) -> [Grade] {
        guard on, let seen else { return [] }
        return grades.filter { !seen.contains($0.id) }.sorted { $0.date < $1.date }
    }

    /// Without the ones still to flip. Not through `gradesPage`: Home asks for them alone, and that works out Jegyek's chart.
    var visibleGrades: [Grade] {
        let hidden = Set(hiddenGrades.map(\.id))
        return hidden.isEmpty ? data.grades : data.grades.filter { !hidden.contains($0.id) }
    }

    /// Jegyek's numbers.
    struct GradesPage {
        /// `visibleGrades`.
        var grades: [Grade]
        var subjects: [GradesLogic.SubjectGrades]
        /// The class's over the subjects with both averages, as the comparison counts it.
        var classes: StatsLogic.ClassComparison?
        var hasTermGrades: Bool
        var average: Double?, running: [(date: Date, value: Double)]

        init(_ grades: [Grade], classAverages: [String: Double]?) {
            self.grades = grades
            subjects = GradesLogic.subjects(grades)
            classes = StatsLogic.classComparison(grades, classAverages: classAverages)
            hasTermGrades = grades.contains { $0.term != nil }
            (average, running) = (grades.overallAverage, grades.overallRunning)
        }
    }
    /// Kept until a grade, the class averages or what is revealed changes: the page asks at every visit and redraw.
    var gradesPage: GradesPage {
        let (data, _, _) = (data, seenGrades, surpriseGrades)  // read, so that a view showing it follows them
        if let madeGradesPage { return madeGradesPage }
        let page = GradesPage(visibleGrades, classAverages: data.classAverages)
        madeGradesPage = page
        return page
    }
    @ObservationIgnored private(set) var madeGradesPage: GradesPage?

    /// University summaries: a hidden grade counts as no result yet, so the averages don't give it away.
    func forSummary(_ courses: [Grade]) -> [Grade] {
        courses.map { c in
            guard isHidden(c) else { return c }
            var c = c
            (c.number, c.text, c.passed) = (nil, nil, nil)
            return c
        }
    }

    /// Only this sync's unseen grades are hidden: they're the ones that can be flipped.
    func isHidden(_ g: Grade) -> Bool {
        guard surpriseGrades, let seen = seenGrades else { return false }
        return !seen.contains(g.id) && data.grades.contains { $0.id == g.id }
    }

    /// Revealed this session, as they were then; they stay in the "új jegyek" section with their note until the next
    /// launch, as the data has them now: a grade deleted since goes, a corrected one loses the note that no longer fits.
    private var revealedAs: [Grade] = []
    private var notesAtReveal: [String: RevealNote] = [:]
    var revealed: [Grade] { revealedAs.compactMap { r in data.grades.first { $0.id == r.id } } }
    var revealNotes: [String: RevealNote] {
        notesAtReveal.filter { id, _ in
            guard let then = revealedAs.first(where: { $0.id == id }), let now = data.grades.first(where: { $0.id == id }) else { return false }
            return (then.number, then.text, then.weight, then.value) == (now.number, now.text, now.weight, now.value)
        }
    }

    var newGradeRows: [Grade] {
        (revealed + hiddenGrades).sorted { $0.date < $1.date }
    }

    func reveal(_ g: Grade) {
        guard isHidden(g) else { return }
        let previous = visibleGrades.filter { $0.subject.id == g.subject.id }
        notesAtReveal[g.id] = g.revealNote(previous: previous, rounding: rounding)
        revealedAs.append(g)
        seenGrades?.insert(g.id)
    }

    private func seedSeenGrades() {
        if seenGrades == nil, data.loadedHistory.contains("grades") { seenGrades = data.usableIDs("grades", data.grades) }
    }

    /// The Keychain outlives a deleted app, settings don't: a fresh install forgets old logins (the parked ones too), an update
    /// keeps them.
    /// - Returns: false while an old login couldn't be removed: not marked done (tried again next launch), and no one
    ///   may be signed in from the Keychain meanwhile. Also false while a login is locked (launched before the phone's
    ///   first unlock, when UserDefaults answers empty too): that is no fresh install, so nothing is deleted or marked.
    /// - startedLocked: this process began so. Its UserDefaults may stay empty after the unlock: it never deletes, the next launch may.
    @discardableResult nonisolated static func forgetLoginsAfterReinstall(_ defaults: UserDefaults = .standard, startedLocked: Bool = false) -> Bool {
        if Login.isLocked { return false }
        guard defaults.object(forKey: Pref.installed) == nil else { return true }
        if [Pref.account, Pref.seenGrades, Pref.lastBackgroundRun].contains(where: { defaults.object(forKey: $0) != nil }) {
            defaults.set(true, forKey: Pref.installed)
            return true
        }
        guard !startedLocked, Token.delete(), NeptunSession.delete(), Keychain.delete(account: Accounts.key) else { return false }
        defaults.set(true, forKey: Pref.installed)
        return true
    }

    /// A login was there but locked: the app was launched before the phone's first unlock (see `FirkaApp`).
    let startedLocked: Bool
    private let afterLocked: Bool

    /// - afterLocked: in place of a store that started locked, in the same process.
    init(afterLocked: Bool = false) {
        (startedLocked, self.afterLocked, loggedIn) = (Login.isLocked, afterLocked, false)
        let before = Self.account
        // nor is anyone signed in while a change of account cut short can't be finished: the settings are the previous one's
        let clean = Self.forgetLoginsAfterReinstall(startedLocked: afterLocked) && Accounts.settle()
        if clean {
            Accounts.reload()  // read while the phone was locked, they are empty
            if Self.account != before || data.updated == nil { readAccount() }  // a change of account was finished just now
        } else {
            data = Snapshot()  // the previous install's or account's student isn't shown either
        }
        var login = clean ? Login.active : nil
        #if DEBUG
        let env = ProcessInfo.processInfo.environment  // the flags: `applyDemo`
        if env["FIRKA_FORCE_REFRESH"] != nil, case .kreta(var t)? = login { t.expiry = .distantPast; login = .kreta(t) }
        if env["FIRKA_DEMO"] != nil {
            UIView.setAnimationsEnabled(env["FIRKA_ANIMATIONS"] != nil)  // UI tests: no animations to wait for, but in the one that looks at them
            _ = UIScrollView.withoutFling
            MotionRecorder.prepare()
            Accounts.forgetAll()
            login = nil
            if env["FIRKA_DEMO"] == "loggedOut" { UserDefaults.standard.set(false, forKey: Pref.demo); Snapshot.delete() }
            HiddenLessons.shared.rules = []
            Personalization.shared.resetAll()
            Renames.shared.subjects = [:]
            Renames.shared.teachers = [:]
            OwnMarks.shared.clear()
            UserDefaults.standard.removeObject(forKey: Pref.surpriseGrades)
            UserDefaults.standard.removeObject(forKey: Pref.timetableMonth)
            UserDefaults.standard.removeObject(forKey: Pref.calendarSync)
            loginPostponed = false
        }
        #endif
        loggedIn = login != nil || UserDefaults.standard.bool(forKey: Pref.demo)
        use(login)
        parked = clean ? Accounts.others() ?? [] : []
        seedSeenGrades()
        if loginPostponed, clean { if login == nil { loginPostponed = false } else { sayLoginExpired() } }
        #if DEBUG
        applyDemo(env)
        #endif
    }

    func login(code: String, pkce: PKCE) async throws {
        let token = try await Kreta.exchange(code: code, verifier: pkce.verifier)
        try Task.checkCancellation()
        guard await signedIn(token) else { throw KretaError.storage }
        await afterLogin()
    }

    /// Either school system's login: notifications and the background refresh (a university's too).
    func afterLogin() async {
        // after the first login the tutorial asks as it closes, having said what the question is for
        if UserDefaults.standard.bool(forKey: Pref.tutorial) { await Notifier.askPermission() }
        Background.schedule(data)
    }

    // MARK: Accounts (Accounts.swift has the stored part)

    /// The parked accounts, as the list shows them.
    private(set) var parked: [Accounts.Parked] = []
    /// Who the active login is; its tokens may be older than the Keychain's.
    private(set) var signedInAs: Login?
    var label: AccountLabel { AccountLabel(name: data.studentName, school: data.schoolName, login: signedInAs) }

    /// Another account of the student's (or a sibling's) is added, the active one parked. One that is there already gets its
    /// login renewed instead, active or parked: KRÉTA says which school's which user it is.
    @discardableResult func signedIn(_ incoming: Token) async -> Bool {
        if case .kreta(let mine)? = Login.active, Login.kreta(incoming).isAccount(of: .kreta(mine)) {
            var token = incoming
            token.loginID = mine.loginID
            let before = Self.account
            guard loginAllowed, token.save() else { error = Self.notSaved; return false }  // the previous login stays as it was
            if Self.account != before {  // a change of account that could only now be finished
                readAccount()
                parked = Accounts.others() ?? []
            }
            let old = Self.account
            Self.newAccount()  // the same account: the previous login's work is still dropped
            Outbox.shared.relogged(from: old)  // ...but not what the student was writing
            use(.kreta(token))
            await enter()
            return true
        }
        let id = (Accounts.all() ?? []).first { $0.login.isAccount(of: .kreta(incoming)) }?.id ?? UUID()
        return await enter(.kreta(incoming).with(id: id), keep: true)
    }

    /// The logins of the last install, settings that can't be read (a process begun before the phone's first unlock) or are
    /// still another account's could be mixed up with a new login's: none until that's over, at the next launch at the latest.
    private var loginAllowed: Bool { Self.forgetLoginsAfterReinstall(startedLocked: afterLocked) && Accounts.settle() }

    /// - prepare: what the new account's folder gets first; before `loginAllowed` it would be cleared away as nobody's.
    private func enter(_ login: Login, keep: Bool, prepare: () -> Void = {}) async -> Bool {
        guard loginAllowed else { error = Self.notSaved; return false }
        prepare()
        guard change(to: login, keep: keep) else { error = Self.notSaved; return false }
        await enter()
        return true
    }

    /// The end of either login: the account's first sync.
    private func enter() async {
        UserDefaults.standard.set(false, forKey: Pref.demo)
        needsReauth = false
        loginPostponed = false
        loggedIn = true
        await Task { await refresh() }.value  // not the caller's: the login sheet closing cancels its task
    }

    /// The active login, for everything the app asks of its school.
    private func use(_ login: Login?) {
        (provider, signedInAs) = (login?.provider, login)
        if case .neptun? = login { data.university = true }  // known from the login: the university tabs even before the first sync lands
        if let login { data.ownerID = login.id }
    }

    /// The account's stored part as it is now.
    private func readAccount() {
        let file = Snapshot.stamp, saved = Snapshot.load()
        seenFile = saved == nil ? nil : file
        written = nil  // another account's, perhaps
        data = saved ?? Accounts.unmoved ?? Snapshot()
        seenGrades = (UserDefaults.standard.array(forKey: Pref.seenGrades) as? [String]).map(Set.init)
        loginPostponed = UserDefaults.standard.bool(forKey: Pref.loginPostponed)
    }

    /// Another account in the active one's place, or nobody (nil): first what is stored, whole or not at all, then what is in
    /// memory, in one go: nothing else runs in between. false: everything is as it was.
    /// - keep: the present one is parked, not logged out.
    func change(to next: Login?, keep: Bool) -> Bool {
        let old = Self.account, left = Login.active
        guard Accounts.change(to: next, keep: keep) else { return false }
        LessonLive.enqueueEndAll()
        weeks = [:]
        otherTerms = [:]
        accountGeneration += 1
        (revealedAs, notesAtReveal) = ([], [:])
        (error, syncFailure, needsReauth) = (nil, nil, false)
        (refreshing, loading) = (nil, false)
        UserDefaults.standard.set(false, forKey: Pref.demo)
        readAccount()
        use(next)
        loggedIn = next != nil
        seedSeenGrades()
        if loginPostponed { sayLoginExpired() }
        parked = Accounts.others() ?? []
        ServerPush.accountChanged()
        Outbox.shared.switched(from: old, parked: left.flatMap { l in parked.first { $0.login.isAccount(of: l) }?.id }, to: next?.id)
        if next == nil { BGTaskScheduler.shared.cancelAllTaskRequests() }
        return true
    }

    /// A tap on a parked account: it's there at once with what it had, then syncs as when the app comes to the front.
    /// false: it couldn't be, `error` says so, and the active one stays.
    @discardableResult func switchAccount(to id: UUID) -> Bool {
        if signedInAs?.id == id { return true }  // a second tap
        // from the Keychain, not the list shown: its login may have been renewed since
        guard let next = Accounts.all()?.first(where: { $0.id == id }), change(to: next.login, keep: true) else {
            error = Self.switchFailed
            return false
        }
        followUp()
        return true
    }

    private func followUp() {
        Background.schedule(data)
        Task { await refreshIfStale() }
        Task { await ServerPush.sync() }
    }

    /// A parked account's logout. false: its login couldn't be removed, it stays.
    @discardableResult func logout(parked id: UUID) -> Bool {
        guard Accounts.forget(id) else { error = Self.logoutFailed; return false }
        parked.removeAll { $0.id == id }
        Outbox.shared.forget(id)
        return true
    }

    static let cacheNotSaved = "Nem sikerült menteni az adatokat a telefonra. Internet nélkül a korábban mentett adatok láthatók."
    /// What went wrong, in words: the server's own error isn't called a missing internet.
    nonisolated static func message(for error: Error) -> String {
        if let k = error as? KretaError { return k.errorDescription ?? "Nem sikerült frissíteni." }
        if error is URLError { return "Nem sikerült kapcsolódni. Ellenőrizd az internetkapcsolatot, és próbáld újra." }
        return "Nem sikerült frissíteni."
    }

    nonisolated static let notSaved = "A bejelentkezést nem sikerült elmenteni. Próbáld újra, vagy zárd be és nyisd meg újra a Firkát."
    static let loginExpired = "A bejelentkezésed lejárt. A korábban letöltött adatok láthatók."
    static let switchFailed = "Nem sikerült fiókot váltani, minden maradt, ahogy volt. Próbáld újra."
    static let logoutFailed = "Nem sikerült kijelentkezni: a mentett bejelentkezést nem lehetett törölni. Próbáld újra."

    /// After hiding/renaming lessons: the widget and the Live Activity read the saved data.
    func lessonsChanged() {
        guard loggedIn else { return }
        adoptBackgroundSnapshot()
        data.writeWidgetData()
        Task { await LessonLive.sync(data.widgetLessons, canStart: true) }  // a handed-over one shows it only as a new one
        Task { await ServerPush.sync() }  // the server applies them at its next poll
    }

    /// Neptun gives no verified user id, so every login starts clean (two students of one university share the institution);
    /// keep the offline data on a re-login once the session proves the same student.
    /// - renewing: from the expired login's page: it takes the place of that login if it's of the same university. Any other
    ///   login is another account.
    @discardableResult func signedIn(neptun incoming: NeptunSession, renewing: Bool = false) async -> Bool {
        let id = UUID()
        if renewing, case .neptun(let old)? = Login.active, old.institution.api == incoming.institution.api {
            return await enter(.neptun(incoming).with(id: id), keep: false) { Accounts.handCalendar(to: id) }
        }
        return await enter(.neptun(incoming).with(id: id), keep: true)
    }

    /// A university term's courses that isn't the current one (downloaded once per launch); nil: it failed.
    func courses(semester: Semester, refresh: Bool = false) async -> [Grade]? {
        if !refresh, let c = otherTerms[semester.id] { return c.courses }
        guard let neptun = provider as? NeptunProvider else { return [] }
        let account = Self.account
        let ticket = (termAsked[semester.id] ?? 0) + 1
        termAsked[semester.id] = ticket
        // a newer request's answer already there stands; an older one's (the last good) is replaced by this one's
        let newer = { self.otherTerms[semester.id].flatMap { $0.ticket > ticket ? $0.courses : nil } }
        do {
            var old = data  // a failed subject keeps this term's last result, not only the current term's
            old.courses = (otherTerms[semester.id]?.courses ?? []) + data.courses
            let c = try await neptun.courses(term: NeptunTerm(value: semester.id, text: semester.name), old: old)
            guard Self.account == account else { return nil }  // another account's by now
            if let newer = newer() { return newer }
            otherTerms[semester.id] = (ticket, c)
            return c
        } catch {
            guard Self.account == account else { return nil }
            reauthIfExpired(error, account: account)
            if let newer = newer() { return newer }
            log.error("term \(semester.id, privacy: .private) failed: \(logSummary(error), privacy: .public)")
            return nil
        }
    }
    /// A download for this account was refused for an expired login: ask for the login again.
    func reauthIfExpired(_ error: Error, account: String?) {
        if case KretaError.reauth = error, Self.account == account, provider != nil { loginRefused(asked: false) }
    }

    /// Other terms' courses, with the request they came from (`termAsked`'s count).
    private var otherTerms: [String: (ticket: Int, courses: [Grade])] = [:]
    private var termAsked: [String: Int] = [:]

    nonisolated static func savedProvider() -> SchoolProvider? {
        Login.active?.provider
    }

    /// The active account's logout: the next parked one comes forward, or the login page.
    /// false: the login couldn't be removed from the Keychain (the next launch would restore it), so nothing changes.
    @discardableResult func logout() -> Bool {
        let next = Accounts.others()?.first?.login
        guard change(to: next, keep: false) else { error = Self.logoutFailed; return false }
        if next != nil { followUp() }
        return true
    }

    /// The account the saved data belongs to (new on every login, logout and change of account); background work writes only
    /// while it matches.
    nonisolated static var account: String? { UserDefaults.standard.string(forKey: Pref.account) }
    nonisolated static func newAccount() { UserDefaults.standard.set(UUID().uuidString, forKey: Pref.account) }

    /// - asked: by the student (a pull, a retry), not by the app coming to the front.
    func refresh(asked: Bool = true) async {
        // one sync per provider: a new account's first sync runs even while the old one's is still downloading
        guard let provider, refreshing !== provider else { return }
        let order = SyncOrder.begin()
        refreshing = provider
        loading = true
        defer { if refreshing === provider { refreshing = nil; loading = false } }
        let base = data  // what the download falls back on
        do {
            var new = try await provider.fetch(old: data)
            // left while it downloaded: nobody sees the news on screen (true: nothing for the phone to announce)
            let server = await (Background.away() ? ServerPush.servesNow() : true)
            let disk = if let ownFile { ownFile } else { await Snapshot.loadAside() }  // nothing waits from here to the save
            guard self.provider === provider else { return }  // logged out (or switched) while downloading
            guard !Task.isCancelled else { return }
            guard SyncOrder.accepts(order) else {
                adoptBackgroundSnapshot()
                return
            }
            appliedOrder = order
            SyncOrder.commit(order)
            log.info("refresh ok: \(new.grades.count, privacy: .public) grades, \(new.lessons.count, privacy: .public) lessons, \(new.absences.count, privacy: .public) absences")
            new.keepLocalState(previous: data, saved: disk, base: base)
            new.keepBodies(from: data)  // a message opened while it downloaded
            data = new
            let saved = write(data)
            if saved { Notifier.post(old: disk ?? base, new: new, server: server) }
            OwnMarks.shared.dropOldTicks(after: new)
            seedSeenGrades()
            weeks = [:]
            error = saved ? nil : Self.cacheNotSaved
            syncFailure = nil
            loginPostponed = false
            CalendarExport.synced(self)
            await LessonLive.sync(data.widgetLessons, canStart: true)
        } catch KretaError.reauth {
            if self.provider === provider { loginRefused(asked: asked) }
        } catch where isCancellation(error) {
        } catch {
            guard self.provider === provider else { return }
            log.error("refresh failed: \(logSummary(error), privacy: .public)")
            self.error = loginPostponed ? Self.loginExpired : Self.message(for: error)
            syncFailure = self.error
        }
    }

    private func adoptBackgroundSnapshot() {
        // the same file as the last time has nothing new; reading it takes a moment, at every return to the app
        let file = Snapshot.stamp
        guard file != seenFile else { return }
        guard let disk = Snapshot.load() else { return }  // couldn't be read this time: not seen
        seenFile = file
        guard disk.updated != nil,
              SyncOrder.committed > appliedOrder || disk.isNewer(than: data) else { return }
        data = disk
        appliedOrder = SyncOrder.committed
        weeks = [:]
        // a newer sync saved meanwhile (a background one) succeeded: the failed one's message goes, nothing else
        if let f = syncFailure {
            syncFailure = nil
            loginPostponed = false
            if error == f { error = nil }
        }
    }

    /// The message, test or homework a link is about; nil when this account doesn't have it. A tapped notification's comes
    /// before `refreshIfStale`: what the background refresh saved is taken first.
    func linkedItem(_ url: URL) -> (any Hashable)? {
        guard let page = AppTab.page(url), let id = AppTab.item(url) else { return nil }
        adoptBackgroundSnapshot()
        switch page {
        case .messages: return data.messages.first { $0.id == id }
        case .tests: return data.tests.first { $0.id == id }
        case .homework: return data.homework.first { $0.id == id }
        default: return nil
        }
    }

    /// As the app closes: by the lessons it has, or a background sync's saved since.
    func scheduleRefresh() {
        adoptBackgroundSnapshot()
        Background.schedule(data)
    }

    func refreshIfStale() async {
        adoptBackgroundSnapshot()
        await LessonLive.sync(data.widgetLessons, canStart: true)
        // either way: one stamped ahead (the clock was set forward, then back) would stay fresh until then
        if let u = data.updated, abs(Date().timeIntervalSince(u)) < 300 { return }
        await refresh(asked: false)
    }

    private static let timetableError = "Nem sikerült betölteni az órarendet."
    /// When each of this session's downloaded weeks (`weeks`) came.
    @ObservationIgnored private var weekFetched: [Date: Date] = [:]

    /// A week the last sync failed (this or next week), downloaded now: into the saved data too, so Home, the widget,
    /// the Live Activity and the next offline launch have it, not only the timetable.
    private func keepWeek(_ week: Date, _ lessons: [Lesson]) async {
        guard let u = data.updated, [u.startOfWeek, u.startOfWeek.adding(days: 7)].contains(week), !data.syncedWeeks.contains(week) else { return }
        data.lessons = data.lessons.filter { !$0.isIn(week: week) } + lessons
        data.syncedWeeks.insert(week)
        var disk = ownFile ?? Snapshot.load() ?? data
        // the same sync's file (by generation: the file keeps whole seconds); a newer sync's stands
        guard disk.generation == data.generation, disk.ownerID == data.ownerID else { return }
        (disk.lessons, disk.syncedWeeks) = (data.lessons, data.syncedWeeks)  // the rest as saved (message state kept meanwhile)
        guard write(disk) else { error = Self.cacheNotSaved; return }
        await LessonLive.sync(data.widgetLessons, canStart: true)
    }

    /// Whether the week's lessons were downloaded since `since` (Settings' calendar export writes only those): by a sync
    /// that finished since, or on their own. A cached week from an older sync isn't. The demo's always are.
    func isVerified(week: Date, since: Date) -> Bool {
        if provider == nil { return isLoaded(week: week) }
        if data.syncedWeeks.contains(week), let u = data.updated, u >= since { return true }
        return weeks[week] != nil && (weekFetched[week] ?? .distantPast) >= since
    }

    /// The weeks downloaded today (Budapest's): by today's sync or on their own. A test's lesson time and end
    /// come only from these; yesterday's sync or a failed week's cached copy isn't one. The demo's always are.
    func trustedWeeks(at now: Date) -> Set<Date> { loadedWeeks.filter { isVerified(week: $0, since: now.startOfDay) } }

    /// Whether a week's lessons are known, so an empty day there is free rather than failed (the demo: always).
    func isLoaded(week: Date) -> Bool { data.syncedWeeks.contains(week) || weeks[week] != nil || provider == nil }

    /// The weeks actually downloaded: the sync's and this session's own (not the demo's "every week"), for how far the
    /// timetable is known.
    var loadedWeeks: Set<Date> { data.syncedWeeks.union(weeks.keys) }

    /// What is known past a free time from one source, for Home and the timetable alike: the downloaded
    /// weeks and every lesson known in them (the sync's, each week downloaded on its own, the search's).
    func ahead(after: Date, search: Bool = true) -> TimetableNav.Ahead? {
        let known = loadedWeeks
        return TimetableNav.ahead(after: after, lessons: known.flatMap(cachedLessons(week:)), loaded: known,
                                  isHidden: HiddenLessons.shared.isHidden, search: search ? aheadSearch : nil)
    }

    /// The search past a break for the next lesson; nil before one ran since the last sync.
    private(set) var aheadSearch: TimetableNav.Search?
    @ObservationIgnored private var aheadAsked: (cleared: Int, week: Date)?
    /// Its `now`, to go on from a failed week once that downloads.
    @ObservationIgnored private var aheadFrom: Date?
    /// A week's downloads since one sync (or account): one from before isn't shared after it.
    private struct WeekRun: Hashable { let week: Date, cleared: Int }
    /// Week downloads in flight, and who waits for them to end.
    @ObservationIgnored private var weekOut: [WeekRun: Int] = [:]
    @ObservationIgnored private var weekSettled: [WeekRun: [CheckedContinuation<Void, Never>]] = [:]
    /// The weeks the search or the calendar's refresh is downloading: the timetable shows such a week from that download
    /// instead of overtaking it.
    @ObservationIgnored private var speculativeOut: Set<WeekRun> = []
    private func run(_ week: Date) -> WeekRun { WeekRun(week: week, cleared: weeksCleared) }
    /// Tests wait on it.
    @ObservationIgnored private(set) var aheadTask: Task<Void, Never>?

    /// When this and next week have no lesson left, downloads the weeks after them one at a time (as the timetable would)
    /// until one has a lesson, one fails, or `TimetableNav.searchWeeks` is reached. Once per sync and week: Home and the
    /// timetable both ask, redraws and tab switches don't repeat it; a sync or another account ends it and allows a new one;
    /// so does the failed week downloading later. The store's own task: a view going away doesn't cancel it halfway.
    /// A week the timetable is already downloading is shared, not overtaken. Its failures are said by the break's
    /// message, not as a failed timetable. The demo's never-downloaded weeks aren't searched.
    func searchAhead(from now: Date) {
        let cleared = weeksCleared, week = now.startOfWeek
        guard provider != nil, aheadAsked.map({ $0.cleared != cleared || $0.week != week }) ?? true,
              let first = TimetableNav.weekToSearch(now: now, ahead: ahead(after: now, search: false)) else { return }
        aheadAsked = (cleared, week)
        aheadFrom = now
        aheadSearch = .running(first)
        let account = Self.account
        aheadTask = Task {
            var result = TimetableNav.Search.done
            while let next = TimetableNav.weekToSearch(now: now, ahead: ahead(after: now, search: false)) {
                aheadSearch = .running(next)
                // the timetable's download of the week is shared; one that ends without it (cancelled) gets one
                // download of the search's own: only that one's failure is the search's
                var own = false
                while weeks[next] == nil && !own {
                    if weekOut[run(next)] == nil {
                        own = true
                        _ = await lessons(week: next, speculative: true)
                    }
                    await settled(next)  // a newer download of the week decides
                    guard Self.account == account, weeksCleared == cleared else { return }  // a sync or another account: theirs
                }
                if weeks[next] == nil { result = .failed(next); break }  // nothing is assumed past a missing week
            }
            aheadSearch = result
        }
    }

    /// Until no download of the week since the last sync is out.
    private func settled(_ week: Date) async {
        let r = run(week)
        while weekOut[r] != nil { await withCheckedContinuation { weekSettled[r, default: []].append($0) } }
    }

    private func finished(_ r: WeekRun) {
        weekOut[r, default: 1] -= 1
        guard weekOut[r] == 0 else { return }
        weekOut[r] = nil
        weekSettled.removeValue(forKey: r)?.forEach { $0.resume() }
    }

    /// Every lesson known now, hidden ones too, each week once (this session's copy over the sync's): what a test's lesson
    /// is looked up in (`HomeLogic.lesson(of:in:)`) and what the search finds.
    /// Worked out once per change of them: every test's row asks.
    var knownLessons: [Lesson] {
        if let known, known.revision == timetableRevision { return known.lessons }
        let lessons = Set(data.lessons.map(\.start.startOfWeek)).union(weeks.keys).flatMap(cachedLessons(week:))
        known = (timetableRevision, lessons)
        return lessons
    }
    @ObservationIgnored private var known: (revision: Int, lessons: [Lesson])?

    /// A week's lessons at hand without a download: this session's copy, or the last sync's (a failed week's cache).
    func cachedLessons(week: Date) -> [Lesson] {
        weeks[week] ?? data.lessons.filter { $0.isIn(week: week) }
    }

    /// - speculative: the search's or the calendar's, not the screen's: a failure isn't said as a failed timetable.
    func lessons(week: Date, speculative: Bool = false) async -> [Lesson] {
        if let w = weeks[week] { return w }
        // being downloaded in the background: its answer, not a second download overtaking it (which would leave the search a
        // "failed" week); if that fails, the timetable asks on its own. The other way round too: overtaken, the timetable would
        // show the week as it was, perhaps empty
        if speculative ? weekOut[run(week)] != nil : speculativeOut.contains(run(week)) {
            await settled(week)
            if let w = weeks[week] { return w }
        }
        let cached = cachedLessons(week: week)
        // the weeks the last sync downloaded come from it, whatever today is; a week it failed is tried again
        guard let provider, !data.syncedWeeks.contains(week) else { return cached }
        let account = Self.account
        let ticket = (weekAsked[week] ?? 0) + 1, cleared = weeksCleared, asked = Date()
        weekAsked[week] = ticket
        let r = run(week)
        weekOut[r, default: 0] += 1
        if speculative { speculativeOut.insert(r) }
        defer {
            if speculative { speculativeOut.remove(r) }
            finished(r)
        }
        // a sync since this request went out: what it knows, never this older answer, a failure or expired login
        // included; a newer request for the week answered meanwhile: its answer
        var overtaken: [Lesson]? {
            if weeksCleared != cleared { return cachedLessons(week: week) }
            guard weekAsked[week] != ticket else { return nil }
            return weeks[week] ?? (data.syncedWeeks.contains(week) ? cachedLessons(week: week) : nil)
        }
        do {
            let w = try await provider.week(week)
            guard Self.account == account else { return [] }  // logged out or switched meanwhile
            if let newer = overtaken { return newer }
            if weekAsked[week] != ticket { return cached }  // a newer request for the week is still out: its answer decides
            weeks[week] = w
            weekFetched[week] = asked  // when the request went out: a download joined later isn't newer than that
            if error == Self.timetableError { error = nil }
            if case .failed(week)? = aheadSearch {  // the search's missing week came after all: on from it
                (aheadSearch, aheadAsked) = (nil, nil)
                if let aheadFrom { searchAhead(from: aheadFrom) }
            }
            await keepWeek(week, w)
            return w
        } catch _ where Self.account != account {
            return []  // the previous account's failure, expired login included, isn't this one's
        } catch _ where overtaken != nil {
            return overtaken ?? cached  // a newer answer stands, an expired login included: that one's session is good
        } catch _ where weekAsked[week] != ticket {
            // a newer request for the week is still out: its answer decides (an error or expired login there is said)
        } catch KretaError.reauth {
            loginRefused(asked: false)
        } catch where isCancellation(error) {
        } catch {
            log.error("week \(week, privacy: .public) failed: \(logSummary(error), privacy: .public)")
            if !speculative { self.error = Self.timetableError }
        }
        return cached
    }

    #if DEBUG
    /// Before a demo started over in the same process (DemoStart): what the replaced store still downloads is dropped.
    static func dropRunningWork() { newAccount() }

    /// UI tests (firka://debug/switch-account): another account replaces this one, as a reauthentication can.
    func demoSwitchAccount() {
        _ = change(to: nil, keep: false)
        startDemo()
        data.studentName = "Kiss Eszter"
        data.save()
    }
    #endif
}
