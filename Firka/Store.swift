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
    /// Week downloads: each week's newest request, and how often a sync replaced the cache (a late answer is older).
    @ObservationIgnored private var weekAsked: [Date: Int] = [:]
    @ObservationIgnored private var weeksCleared = 0
    private var appliedOrder = SyncOrder.committed
    private var refreshing: SchoolProvider?
    /// The logged-in school system; internal so tests can plug in their own.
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

    /// Full text of a teacher message: downloaded once, then kept with the cached data.
    /// nil: nothing to download (not a teacher message, or the demo). A failed download throws.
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
            log.error("message \(id, privacy: .public) failed: \(String(describing: error), privacy: .public)")
            throw error
        }
    }
    var isDemo: Bool { UserDefaults.standard.bool(forKey: Pref.demo) }

    var rounding = Rounding.load() { didSet { rounding.save() } }

    // MARK: Surprise grades (firka's "meglepetés jegyek")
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

    /// The grades still to flip, oldest first. `seen` is nil before the first sync: nothing is a surprise then.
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

    /// Only the grades to flip (this sync's, not seen yet): anything else, like another term's, can't be flipped, so isn't hidden.
    func isHidden(_ g: Grade) -> Bool {
        guard surpriseGrades, let seen = seenGrades else { return false }
        return !seen.contains(g.id) && data.grades.contains { $0.id == g.id }
    }

    /// Revealed this session; they stay in the "új jegyek" section with their note until the next launch.
    private(set) var revealed: [Grade] = []
    private(set) var revealNotes: [String: RevealNote] = [:]

    var newGradeRows: [Grade] {
        (revealed + hiddenGrades).sorted { $0.date < $1.date }
    }

    func reveal(_ g: Grade) {
        guard isHidden(g) else { return }
        let previous = visibleGrades.filter { $0.subject.id == g.subject.id }
        revealNotes[g.id] = g.revealNote(previous: previous, rounding: rounding)
        revealed.append(g)
        seenGrades?.insert(g.id)
    }

    private func seedSeenGrades() {
        if seenGrades == nil, data.updated != nil { seenGrades = Set(data.grades.map(\.id)) }
    }

    /// iOS keeps Keychain items when the app is deleted, but not its settings: the first launch of an installation
    /// forgets the logins a deleted copy left behind, so deleting Firka signs out and a reinstall starts clean. An
    /// update from a build before this marker has its settings (a login, a sync, a background run): kept.
    nonisolated static func forgetLoginsAfterReinstall(_ defaults: UserDefaults = .standard) {
        guard defaults.object(forKey: Pref.installed) == nil else { return }
        defaults.set(true, forKey: Pref.installed)
        if [Pref.account, Pref.seenGrades, Pref.lastBackgroundRun].contains(where: { defaults.object(forKey: $0) != nil }) { return }
        Token.delete()
        NeptunSession.delete()
    }

    init() {
        Self.forgetLoginsAfterReinstall()
        var token = Token.load()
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
        let env = ProcessInfo.processInfo.environment
        if env["FIRKA_FORCE_REFRESH"] != nil { token?.expiry = .distantPast }
        if env["FIRKA_DEMO"] != nil {
            UIView.setAnimationsEnabled(false)  // UI tests: no waiting for every push and tab switch to finish animating
            Token.delete()
            NeptunSession.delete()
            token = nil
            if env["FIRKA_DEMO"] == "loggedOut" { UserDefaults.standard.set(false, forKey: Pref.demo); Snapshot.delete() }
            HiddenLessons.shared.rules = []
            Renames.shared.subjects = [:]
            Renames.shared.teachers = [:]
            UserDefaults.standard.removeObject(forKey: Pref.surpriseGrades)
            UserDefaults.standard.removeObject(forKey: Pref.timetableMonth)
        }
        #endif
        let saved: SchoolProvider? = token.map(KretaProvider.init(token:)) ?? NeptunSession.load().map(NeptunProvider.init(session:))
        provider = saved
        loggedIn = saved != nil || UserDefaults.standard.bool(forKey: Pref.demo)
        if saved is NeptunProvider { data.university = true }
        if let token { data.ownerID = token.loginID }
        else if let session = NeptunSession.load() { data.ownerID = session.loginID }
        seedSeenGrades()
        // raw KRÉTA answers an earlier debug build saved (FIRKA_PROBE, removed): personal data, not kept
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
            let monday = Date().startOfWeek, friday = monday.adding(days: 4)
            data.lessons = data.lessons.filter { $0.start.startOfDay != friday }.map { l in
                var l = l
                if l.start.startOfDay == monday { l.cancelled = true; l.stateText = "Elmaradt" }
                return l
            }
            let nine = Calendar.hu.date(bySettingHour: 9, minute: 0, second: 0, of: monday.adding(days: 5))!
            data.lessons.append(Lesson(id: "sat", start: nine, end: nine.addingTimeInterval(3600), name: "fizika", number: 1,
                                       cancelled: true, stateText: "Elmaradt"))
            data.save()
        }
        if env["FIRKA_DEMO"] == "offline" {
            provider = OfflineDemo()
            data.syncedWeeks = [Date().startOfWeek]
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

    /// After a successful login: keep the token and sync.
    @discardableResult func signedIn(_ incoming: Token) async -> Bool {
        let previous = Token.load()
        var token = incoming
        let same = previous?.iss == token.iss && previous?.username == token.username && !token.username.isEmpty
        token.loginID = same ? previous?.loginID : UUID()
        guard token.save() else { error = Self.notSaved; return false }
        if !same {
            clearAccountData()  // another account (or none before): don't mix data or "seen" grades
        } else {
            Self.newAccount()  // the same one again: work the previous login started is still dropped
        }
        data.ownerID = token.loginID
        NeptunSession.delete()  // one account at a time
        UserDefaults.standard.set(false, forKey: Pref.demo)
        provider = KretaProvider(token: token)
        needsReauth = false
        loggedIn = true
        await refresh()
        return true
    }

    static let cacheNotSaved = "Az adatokat nem sikerült elmenteni (megtelt a tárhely?): offline a korábbiak látszanak."
    /// What went wrong, in words: the server's own error isn't called a missing internet.
    nonisolated static func message(for error: Error) -> String {
        if let k = error as? KretaError { return k.errorDescription ?? "Nem sikerült frissíteni." }
        if error is URLError { return "Nem sikerült frissíteni (nincs internet?)." }
        return "Nem sikerült frissíteni."
    }

    static let notSaved = "A bejelentkezést nem sikerült elmenteni. Próbáld újra."

    /// After hiding/renaming lessons: the widget and the Live Activity read the saved data.
    func lessonsChanged() {
        guard loggedIn else { return }
        adoptBackgroundSnapshot()
        data.writeWidgetData()
        Task { await LessonLive.sync(data.widgetLessons, canStart: false) }
        Task { await ServerPush.sync() }  // the server applies the hidden lessons and names from its next poll
    }

    /// After logging in on a university's Neptun page (NeptunLoginSheet): keep the session and sync.
    @discardableResult func signedIn(neptun incoming: NeptunSession) async -> Bool {
        var session = incoming
        session.loginID = UUID()
        guard session.save() else { error = Self.notSaved; return false }
        // ponytail: Neptun gives no verified user id, so every login starts clean (two students of one university
        // share the institution); keep the offline data on a re-login once the session proves the same student
        clearAccountData()
        data.university = true  // known from the login: the university tabs even before the first sync lands
        Token.delete()  // one account at a time
        data.ownerID = session.loginID
        UserDefaults.standard.set(false, forKey: Pref.demo)
        provider = NeptunProvider(session: session)
        needsReauth = false
        loggedIn = true
        await refresh()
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
            let c = try await neptun.courses(term: NeptunTerm(value: semester.id, text: semester.name), old: data)
            guard Self.account == account else { return nil }  // another account's by now
            if let newer = newer() { return newer }
            otherTerms[semester.id] = (ticket, c)
            return c
        } catch {
            guard Self.account == account else { return nil }
            if let newer = newer() { return newer }
            log.error("term \(semester.id, privacy: .public) failed: \(String(describing: error), privacy: .public)")
            return nil
        }
    }
    /// Other terms' courses, with the request they came from (`termAsked`'s count).
    private var otherTerms: [String: (ticket: Int, courses: [Grade])] = [:]
    private var termAsked: [String: Int] = [:]

    /// The school system logged in on this phone (KRÉTA token or Neptun session in the Keychain).
    nonisolated static func savedProvider() -> SchoolProvider? {
        Token.load().map(KretaProvider.init(token:)) ?? NeptunSession.load().map(NeptunProvider.init(session:))
    }

    func logout() {
        Token.delete()
        NeptunSession.delete()
        BGTaskScheduler.shared.cancelAllTaskRequests()
        UserDefaults.standard.set(false, forKey: Pref.demo)
        provider = nil
        clearAccountData()
        loggedIn = false
    }

    /// Which login the saved data belongs to (a new one on every login and logout): work started for one
    /// (the background refresh) writes and announces only while it's the same.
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
        // the account's own content goes with it; the device's settings (rounding, notification kinds,
        // surprise grades, Live Activity, timetable view) stay
        HiddenLessons.shared.rules = []
        Renames.shared.subjects = [:]
        Renames.shared.teachers = [:]
        UserDefaults.standard.set(false, forKey: Pref.serverPush)  // the server polls the previous account
        UserDefaults.standard.removeObject(forKey: Pref.serverAccount)
        UNUserNotificationCenter.current().removeAllDeliveredNotifications()  // the previous account's grades and messages
        seenGrades = nil
        revealed = []
        revealNotes = [:]
        error = nil
    }

    func refresh() async {
        // one sync per provider: a new account's first sync runs even while the old one's is still downloading
        guard let provider, refreshing !== provider else { return }
        let order = SyncOrder.begin()
        refreshing = provider
        loading = true
        defer { if refreshing === provider { refreshing = nil; loading = false } }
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
            new.keepLocalState(previous: data, saved: Snapshot.load())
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
            log.error("refresh failed: \(String(describing: error), privacy: .public)")
            self.error = Self.message(for: error)
        }
    }

    private func adoptBackgroundSnapshot() {
        guard let disk = Snapshot.load(), let updated = disk.updated,
              SyncOrder.committed > appliedOrder || updated > (data.updated ?? .distantPast) else { return }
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

    /// Lessons for any week (cached in memory; the current two weeks come from the snapshot).
    private static let timetableError = "Nem sikerült betölteni az órarendet."

    /// Whether a week's lessons are known (the last sync's, or downloaded since), so an empty day there is free;
    /// otherwise it may just have failed. The demo has nothing to download: what it has is all there is.
    func isLoaded(week: Date) -> Bool { data.syncedWeeks.contains(week) || weeks[week] != nil || provider == nil }

    func lessons(week: Date) async -> [Lesson] {
        if let w = weeks[week] { return w }
        let end = week.adding(days: 7)
        let cached = data.lessons.filter { $0.start >= week && $0.start < end }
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
            if error == Self.timetableError { error = nil }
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
            log.error("week \(week, privacy: .public) failed: \(String(describing: error), privacy: .public)")
            self.error = Self.timetableError
        }
        return cached
    }

    #if DEBUG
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
