import SwiftUI
import BackgroundTasks
import UserNotifications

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
    var data = Snapshot.load() ?? Snapshot()
    var loggedIn: Bool
    var needsReauth = false
    var loading = false
    var error: String?
    private var weeks: [Date: [Lesson]] = [:] { didSet { if weeks.isEmpty { weeksCleared += 1 } } }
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
        var disk = Snapshot.load() ?? data
        disk.keepBodies(from: data)
        disk.save(widget: false)
    }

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
    /// New with every account change: the screens start over (MainTabs' id), keeping no previous student's page.
    private(set) var accountGeneration = 0
    var isDemo: Bool { UserDefaults.standard.bool(forKey: Pref.demo) }

    var rounding = Rounding.load() { didSet { rounding.save() } }

    // MARK: Surprise grades
    // New grades stay hidden (also from averages) until their card is flipped on the home screen.

    var surpriseGrades = Pref.on(Pref.surpriseGrades) {
        didSet {
            UserDefaults.standard.set(surpriseGrades, forKey: Pref.surpriseGrades)
            if surpriseGrades { seenGrades = Set(data.grades.map(\.id)) }  // only grades from now on are surprises
        }
    }

    /// Grade UIDs already seen. nil until the first sync, which is seeded silently.
    private var seenGrades = (UserDefaults.standard.array(forKey: Pref.seenGrades) as? [String]).map(Set.init) {
        didSet { UserDefaults.standard.set(seenGrades.map(Array.init), forKey: Pref.seenGrades) }
    }

    var hiddenGrades: [Grade] { Self.surprises(data.grades, seen: seenGrades, on: surpriseGrades) }

    /// Grades still to flip, oldest first; none before the first sync (`seen` is nil).
    nonisolated static func surprises(_ grades: [Grade], seen: Set<String>?, on: Bool) -> [Grade] {
        guard on, let seen else { return [] }
        return grades.filter { !seen.contains($0.id) }.sorted { $0.date < $1.date }
    }

    var visibleGrades: [Grade] {
        let hidden = Set(hiddenGrades.map(\.id))
        return data.grades.filter { !hidden.contains($0.id) }
    }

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
        if seenGrades == nil, data.updated != nil { seenGrades = Set(data.grades.map(\.id)) }
    }

    /// The Keychain outlives a deleted app, settings don't: a fresh install forgets old logins, an update keeps them.
    /// - Returns: false while an old login couldn't be removed: not marked done (tried again next launch), and no one
    ///   may be signed in from the Keychain meanwhile.
    @discardableResult nonisolated static func forgetLoginsAfterReinstall(_ defaults: UserDefaults = .standard) -> Bool {
        guard defaults.object(forKey: Pref.installed) == nil else { return true }
        if [Pref.account, Pref.seenGrades, Pref.lastBackgroundRun].contains(where: { defaults.object(forKey: $0) != nil }) {
            defaults.set(true, forKey: Pref.installed)
            return true
        }
        guard Token.delete(), NeptunSession.delete() else { return false }
        defaults.set(true, forKey: Pref.installed)
        return true
    }

    init() {
        let clean = Self.forgetLoginsAfterReinstall()
        var token = clean ? Token.load() : nil
        if !clean { data = Snapshot() }  // the previous install's student isn't shown either
        #if DEBUG
        // Dev hooks, set via `SIMCTL_CHILD_<name>=… xcrun simctl launch`:
        //   FIRKA_FORCE_REFRESH=1  pretend the access token expired (tests token renewal)
        //   FIRKA_HIDE_NEWEST=N    re-hide the N newest grades (tests surprise grades)
        //   FIRKA_DEMO=1           start over in demo mode (UI tests)
        //   FIRKA_DEMO=noClassAverages  the same without class averages (a school that hides them)
        //   FIRKA_DEMO=reportCard       the same with half-year grades (the report card)
        //   FIRKA_DEMO=neptun           a university's data instead (credits, exams)
        //   FIRKA_DEMO=loggedOut        no demo: the login screen, everything cleared
        //   FIRKA_DEMO=offline          the demo with nothing reachable; next week's download failed in the last sync
        //   FIRKA_DEMO=offlineFirst     logged in, nothing reachable, nothing ever loaded
        //   FIRKA_DEMO=freeDays         the demo with this week's Monday all cancelled, its Friday free and a working
        //                               Saturday whose only lesson (09:00–10:00) is cancelled
        //   FIRKA_DEMO=noMessages       the demo with every message source loaded and empty
        //   FIRKA_DEMO=partialMessages  the demo whose notices (Faliújság) never loaded
        //   FIRKA_DEMO=slowWeeks        only this week synced; every other week answers after 3 s (see SlowDemo), last week
        //                               with a working Saturday
        //   FIRKA_DEMO=schoolBreak      a break on FIRKA_HOME_NOW's weekend: lessons that week, the next week empty, nothing after
        //   FIRKA_DEMO=finishedTest     the demo with today's test in a maths lesson 10:45–11:30 (FIRKA_HOME_NOW's day)
        //   FIRKA_HOME_NOW=<ISO 8601>   Home's clock, fixed
        //   FIRKA_DEMO=reauth           the demo with its login expired (the re-login screen)
        //   FIRKA_FAIL_KEYCHAIN_DELETE=1  the Keychain refuses deletions (a failed logout)
        let env = ProcessInfo.processInfo.environment
        if env["FIRKA_FORCE_REFRESH"] != nil { token?.expiry = .distantPast }
        if env["FIRKA_DEMO"] != nil {
            UIView.setAnimationsEnabled(false)  // UI tests: no animations to wait for
            Token.delete()
            NeptunSession.delete()
            token = nil
            if env["FIRKA_DEMO"] == "loggedOut" { UserDefaults.standard.set(false, forKey: Pref.demo); Snapshot.delete() }
            HiddenLessons.shared.rules = []
            Personalization.shared.resetAll()
            Renames.shared.subjects = [:]
            Renames.shared.teachers = [:]
            UserDefaults.standard.removeObject(forKey: Pref.surpriseGrades)
            UserDefaults.standard.removeObject(forKey: Pref.timetableMonth)
            UserDefaults.standard.removeObject(forKey: Pref.calendarSync)
        }
        #endif
        let saved: SchoolProvider? = token.map(KretaProvider.init(token:)) ?? (clean ? NeptunSession.load().map(NeptunProvider.init(session:)) : nil)
        provider = saved
        loggedIn = saved != nil || UserDefaults.standard.bool(forKey: Pref.demo)
        if saved is NeptunProvider { data.university = true }
        if let token { data.ownerID = token.loginID }
        else if clean, let session = NeptunSession.load() { data.ownerID = session.loginID }
        seedSeenGrades()
        // an old debug build's raw KRÉTA dumps (personal data)
        try? FileManager.default.removeItem(at: FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("probe"))
        #if DEBUG
        if let demo = env["FIRKA_DEMO"], demo != "loggedOut" { startDemo(university: demo == "neptun") }
        if env["FIRKA_DEMO"] == "noClassAverages" { data.classAverages = nil; data.save() }
        if env["FIRKA_DEMO"] == "noMessages" { data.messageList = []; data.save() }
        if env["FIRKA_DEMO"] == "partialMessages" {
            data.messageList.removeAll { $0.source == "n" }
            data.messageSources.remove("n")
            data.save()
        }
        if env["FIRKA_DEMO"] == "freeDays" {
            data = .freeDaysDemo(data, monday: Date().startOfWeek)
            data.save()
        }
        if env["FIRKA_DEMO"] == "schoolBreak" {
            data = .schoolBreakDemo(data, now: HomeLogic.now(Date()))
            data.save()
        }
        if env["FIRKA_DEMO"] == "finishedTest" {
            data = .finishedTestDemo(data, now: HomeLogic.now(Date()))
            data.save()
        }
        if env["FIRKA_DEMO"] == "offline" {
            provider = OfflineDemo()
            data.syncedWeeks = [Date().startOfWeek]
            data.save()
        }
        if env["FIRKA_DEMO"] == "slowWeeks" {
            let monday = Date().startOfWeek
            data.lessons.removeAll { $0.start >= monday.adding(days: 7) }
            provider = SlowDemo(thisWeek: data.lessons.filter { $0.start >= monday })
            data.syncedWeeks = [monday]
            data.save()
        }
        if env["FIRKA_DEMO"] == "offlineFirst" {
            provider = OfflineDemo()
            data = Snapshot()
            data.save()
        }
        if env["FIRKA_DEMO"] == "reportCard" {
            let half = data.grades.prefix(3).map { g in
                var h = g
                h.id += "-half"
                h.kind = .halfYear
                h.kindText = "Félévi jegy"
                h.weight = nil
                return h
            }
            data.grades += half
            seenGrades?.formUnion(half.map(\.id))
            data.save()
        }
        if env["FIRKA_DEMO"] == "reauth" { needsReauth = true }
        if env["FIRKA_FAIL_KEYCHAIN_DELETE"] != nil { TestFault.keychainDeletes = true }  // after the demo's own clean-up
        if let n = env["FIRKA_HIDE_NEWEST"].flatMap(Int.init) {
            seenGrades = Set(data.grades.sorted { $0.date < $1.date }.dropLast(n).map(\.id))
        }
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
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
        Background.schedule()
    }

    @discardableResult func signedIn(_ incoming: Token) async -> Bool {
        let previous = Token.load()
        var token = incoming
        let same = previous?.iss == token.iss && previous?.username == token.username && !token.username.isEmpty
        token.loginID = same ? previous?.loginID : UUID()
        guard token.save() else { error = Self.notSaved; return false }  // the previous login stays as it was
        // one account at a time. A Neptun login that can't go is taken back with this one; if this one can't go either,
        // it's what every launch restores, and only logout or a reinstall remove it, both of them the Neptun one too
        if !NeptunSession.delete(), Token.delete() { error = Self.switchFailed; return false }
        if !same {
            clearAccountData()  // another account (or none before): don't mix data or "seen" grades
        } else {
            Self.newAccount()  // the same account: the previous login's work is still dropped
        }
        data.ownerID = token.loginID
        UserDefaults.standard.set(false, forKey: Pref.demo)
        provider = KretaProvider(token: token)
        needsReauth = false
        loggedIn = true
        await Task { await refresh() }.value  // not the caller's: the login sheet closing cancels its task
        return true
    }

    static let cacheNotSaved = "Nem sikerült menteni az adatokat a telefonra. Internet nélkül a korábban mentett adatok láthatók."
    /// What went wrong, in words: the server's own error isn't called a missing internet.
    nonisolated static func message(for error: Error) -> String {
        if let k = error as? KretaError { return k.errorDescription ?? "Nem sikerült frissíteni." }
        if error is URLError { return "Nem sikerült kapcsolódni. Ellenőrizd az internetkapcsolatot, és próbáld újra." }
        return "Nem sikerült frissíteni."
    }

    static let notSaved = "A bejelentkezést nem sikerült elmenteni. Próbáld újra."
    static let switchFailed = "A korábbi fiók bejelentkezését nem sikerült törölni, ezért nem történt fiókváltás. Próbáld újra."

    /// After hiding/renaming lessons: the widget and the Live Activity read the saved data.
    func lessonsChanged() {
        guard loggedIn else { return }
        adoptBackgroundSnapshot()
        data.writeWidgetData()
        Task { await LessonLive.sync(data.widgetLessons, canStart: false) }
        Task { await ServerPush.sync() }  // the server applies them at its next poll
    }

    @discardableResult func signedIn(neptun incoming: NeptunSession) async -> Bool {
        var session = incoming
        session.loginID = UUID()
        guard session.save() else { error = Self.notSaved; return false }
        // the KRÉTA token comes first at launch: still there, the switch didn't happen (the new login is taken back)
        guard Token.delete() else { NeptunSession.delete(); error = Self.switchFailed; return false }
        // Neptun gives no verified user id, so every login starts clean (two students of one university
        // share the institution); keep the offline data on a re-login once the session proves the same student
        clearAccountData()
        data.university = true  // known from the login: the university tabs even before the first sync lands
        data.ownerID = session.loginID
        UserDefaults.standard.set(false, forKey: Pref.demo)
        provider = NeptunProvider(session: session)
        needsReauth = false
        loggedIn = true
        await Task { await refresh() }.value  // not the caller's: the login sheet closing cancels its task
        return true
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
        if case KretaError.reauth = error, Self.account == account, provider != nil { needsReauth = true }
    }

    /// Other terms' courses, with the request they came from (`termAsked`'s count).
    private var otherTerms: [String: (ticket: Int, courses: [Grade])] = [:]
    private var termAsked: [String: Int] = [:]

    nonisolated static func savedProvider() -> SchoolProvider? {
        Token.load().map(KretaProvider.init(token:)) ?? NeptunSession.load().map(NeptunProvider.init(session:))
    }

    /// false: the login couldn't be removed from the Keychain (the next launch would restore it), so nothing changes.
    @discardableResult func logout() -> Bool {
        guard Token.delete(), NeptunSession.delete() else {
            error = "Nem sikerült kijelentkezni: a mentett bejelentkezést nem lehetett törölni. Próbáld újra."
            return false
        }
        BGTaskScheduler.shared.cancelAllTaskRequests()
        UserDefaults.standard.set(false, forKey: Pref.demo)
        provider = nil
        clearAccountData()
        loggedIn = false
        return true
    }

    /// The account the saved data belongs to (new on every login and logout); background work writes only while it matches.
    nonisolated static var account: String? { UserDefaults.standard.string(forKey: Pref.account) }
    private static func newAccount() { UserDefaults.standard.set(UUID().uuidString, forKey: Pref.account) }

    private func clearAccountData() {
        LessonLive.enqueueEndAll()
        Snapshot.delete()
        try? FileManager.default.removeItem(at: FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("attachments"))
        data = Snapshot()
        weeks = [:]
        otherTerms = [:]
        Self.newAccount()
        accountGeneration += 1
        // the account's data goes, the device's settings stay
        HiddenLessons.shared.rules = []
        Renames.shared.subjects = [:]
        Renames.shared.teachers = [:]
        UserDefaults.standard.set(false, forKey: Pref.serverPush)  // the server polls the previous account
        UserDefaults.standard.set(false, forKey: Pref.calendarSync)  // its calendar stays until removed in Settings
        UserDefaults.standard.removeObject(forKey: Pref.serverAccount)
        ServerPush.toggled(on: false)  // a takeover still pending carries the previous account's names and rules
        UNUserNotificationCenter.current().removeAllDeliveredNotifications()  // the previous account's grades and messages
        seenGrades = nil
        revealedAs = []
        notesAtReveal = [:]
        error = nil
    }

    func refresh() async {
        // one sync per provider: a new account's first sync runs even while the old one's is still downloading
        guard let provider, refreshing !== provider else { return }
        let order = SyncOrder.begin()
        refreshing = provider
        loading = true
        defer { if refreshing === provider { refreshing = nil; loading = false } }
        let base = data  // what the download falls back on
        do {
            var new = try await provider.fetch(old: data)
            guard self.provider === provider else { return }  // logged out (or switched) while downloading
            guard !Task.isCancelled else { return }
            guard SyncOrder.accepts(order) else {
                adoptBackgroundSnapshot()
                return
            }
            appliedOrder = order
            SyncOrder.commit(order)
            log.info("refresh ok: \(new.grades.count, privacy: .public) grades, \(new.lessons.count, privacy: .public) lessons, \(new.absences.count, privacy: .public) absences")
            new.keepLocalState(previous: data, saved: Snapshot.load(), base: base)
            new.keepBodies(from: data)  // a message opened while it downloaded
            data = new
            let saved = data.save()
            seedSeenGrades()
            weeks = [:]
            error = saved ? nil : Self.cacheNotSaved
            await LessonLive.sync(data.widgetLessons, canStart: true)
        } catch KretaError.reauth {
            if self.provider === provider { needsReauth = true }
        } catch where isCancellation(error) {
        } catch {
            guard self.provider === provider else { return }
            log.error("refresh failed: \(logSummary(error), privacy: .public)")
            self.error = Self.message(for: error)
        }
    }

    private func adoptBackgroundSnapshot() {
        guard let disk = Snapshot.load(), disk.updated != nil,
              SyncOrder.committed > appliedOrder || disk.isNewer(than: data) else { return }
        data = disk
        appliedOrder = SyncOrder.committed
        weeks = [:]
    }

    func refreshIfStale() async {
        adoptBackgroundSnapshot()
        await LessonLive.sync(data.widgetLessons, canStart: true)
        if let u = data.updated, Date().timeIntervalSince(u) < 300 { return }
        await refresh()
    }

    private static let timetableError = "Nem sikerült betölteni az órarendet."
    /// When each of this session's downloaded weeks (`weeks`) came.
    @ObservationIgnored private var weekFetched: [Date: Date] = [:]

    /// A week the last sync failed (this or next week), downloaded now: into the saved data too, so Home, the widget,
    /// the Live Activity and the next offline launch have it, not only the timetable.
    private func keepWeek(_ week: Date, _ lessons: [Lesson]) async {
        guard let u = data.updated, [u.startOfWeek, u.startOfWeek.adding(days: 7)].contains(week), !data.syncedWeeks.contains(week) else { return }
        let inWeek = { (l: Lesson) in l.start >= week && l.start < week.adding(days: 7) }
        data.lessons = data.lessons.filter { !inWeek($0) } + lessons
        data.syncedWeeks.insert(week)
        var disk = Snapshot.load() ?? data
        // the same sync's file (by generation: the file keeps whole seconds); a newer sync's stands
        guard disk.generation == data.generation, disk.ownerID == data.ownerID else { return }
        (disk.lessons, disk.syncedWeeks) = (data.lessons, data.syncedWeeks)  // the rest as saved (message state kept meanwhile)
        guard disk.save() else { error = Self.cacheNotSaved; return }
        await LessonLive.sync(data.widgetLessons, canStart: true)
    }

    /// Whether the week's lessons were downloaded since `since` (Settings' calendar export writes only those): by a sync
    /// that finished since, or on their own. A cached week from an older sync isn't. The demo's always are.
    func isVerified(week: Date, since: Date) -> Bool {
        if provider == nil { return isLoaded(week: week) }
        if data.syncedWeeks.contains(week), let u = data.updated, u >= since { return true }
        return weeks[week] != nil && (weekFetched[week] ?? .distantPast) >= since
    }

    /// Whether a week's lessons are known, so an empty day there is free rather than failed (the demo: always).
    func isLoaded(week: Date) -> Bool { data.syncedWeeks.contains(week) || weeks[week] != nil || provider == nil }

    /// The weeks actually downloaded: the sync's and this session's own (not the demo's "every week"), for how far the
    /// timetable is known (#107).
    var loadedWeeks: Set<Date> { data.syncedWeeks.union(weeks.keys) }

    /// The last free day from `day` on, from one source (#112): the downloaded weeks and every lesson known in them (the
    /// sync's, and each week downloaded on its own this session), so a free period never runs past a known lesson.
    func freeUntil(from day: Date) -> Date? {
        let known = loadedWeeks
        return TimetableNav.freeUntil(from: day, lessonDays: TimetableNav.lessonDays(known.flatMap(cachedLessons(week:))), loaded: known)
    }

    /// A week's lessons at hand without a download: this session's copy, or the last sync's (a failed week's cache).
    func cachedLessons(week: Date) -> [Lesson] {
        weeks[week] ?? data.lessons.filter { $0.start >= week && $0.start < week.adding(days: 7) }
    }

    func lessons(week: Date) async -> [Lesson] {
        if let w = weeks[week] { return w }
        let end = week.adding(days: 7)
        let cached = cachedLessons(week: week)
        // the weeks the last sync downloaded come from it, whatever today is; a week it failed is tried again
        guard let provider, !data.syncedWeeks.contains(week) else { return cached }
        let account = Self.account
        let ticket = (weekAsked[week] ?? 0) + 1, cleared = weeksCleared
        weekAsked[week] = ticket
        // a newer request for the week, or a sync, answered meanwhile: theirs is newer than this answer
        var overtaken: [Lesson]? {
            guard weekAsked[week] != ticket || weeksCleared != cleared else { return nil }
            return weeks[week] ?? (data.syncedWeeks.contains(week) ? data.lessons.filter { $0.start >= week && $0.start < end } : nil)
        }
        do {
            let w = try await provider.week(week)
            guard Self.account == account else { return [] }  // logged out or switched meanwhile
            if let newer = overtaken { return newer }
            if weekAsked[week] != ticket { return cached }  // a newer request for the week is still out: its answer decides
            weeks[week] = w
            weekFetched[week] = Date()
            if error == Self.timetableError { error = nil }
            await keepWeek(week, w)
            return w
        } catch _ where Self.account != account {
            return []  // the previous account's failure, expired login included, isn't this one's
        } catch _ where overtaken != nil {
            return overtaken ?? cached  // a newer answer stands, an expired login included: that one's session is good
        } catch _ where weekAsked[week] != ticket {
            // a newer request for the week is still out: its answer decides (an error or expired login there is said)
        } catch KretaError.reauth {
            needsReauth = true
        } catch where isCancellation(error) {
        } catch {
            log.error("week \(week, privacy: .public) failed: \(logSummary(error), privacy: .public)")
            self.error = Self.timetableError
        }
        return cached
    }

    #if DEBUG
    /// UI tests (firka://debug/switch-account): another account replaces this one, as a reauthentication can.
    func demoSwitchAccount() {
        clearAccountData()
        startDemo()
        data.studentName = "Kiss Eszter"
        data.save()
    }

    func startDemo(university: Bool = false) {
        UserDefaults.standard.set(true, forKey: Pref.demo)
        data = university ? .universityDemo : .demo
        let monday = Date().startOfWeek
        data.syncedWeeks = [monday, monday.adding(days: 7)]
        data.save()
        // leave the 3 newest grades as surprises
        seenGrades = Set(data.grades.sorted { $0.date < $1.date }.dropLast(3).map(\.id))
        loggedIn = true
    }
    #endif
}
