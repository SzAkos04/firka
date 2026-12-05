import SwiftUI
import BackgroundTasks
import UserNotifications
import WidgetKit

/// Everything shown in the app; cached to disk so the app opens instantly and works offline.
struct Snapshot: Codable {
    var ownerID: UUID?
    var courseListUnavailable: Bool?
    var studentName = ""
    var schoolName: String?
    var grades: [Grade] = []
    var lessons: [Lesson] = []       // this week + next week
    var absences: [Absence] = []
    var homework: [Homework] = []
    var tests: [AnnouncedTest] = []
    /// As the lists give them (teacher messages shortened); `messages` adds the full texts downloaded since.
    var messageList: [Message] = []
    /// From a university's Neptun: Grades shows credits and averages, the absences tab shows exams.
    var university = false
    /// University only: the current term's courses (a grade where there is a result) and the terms.
    var courses: [Grade] = []
    var semesters: [Semester] = []
    var exams: [Exam] = []
    /// Message sources (id prefixes) that have loaded at least once: a source's first list is a baseline, not news.
    var messageSources: Set<String> = []
    var classAverages: [String: Double]?  // subject id -> class average
    var messageBodies: [String: String]?  // full message texts by message id
    var readMessageIDs: Set<String>?
    var starredMessageIDs: Set<String>?
    /// The timetable weeks (Mondays) the last sync downloaded; the others are downloaded when shown.
    var syncedWeeks: Set<Date> = []
    var updated: Date?
    /// The ids of a kind that came back empty right after it had items (KRÉTA's stale-session answer): the
    /// notifications' baseline for it until items arrive. An empty kind without an entry is verified empty.
    var knownIDs: [String: [String]]?

    /// v2: the app's own models (Domain.swift). The KRÉTA-shaped cache of earlier builds is dropped, one sync refills it.
    static var file: URL { Shared.containerURL.appendingPathComponent("snapshot-v2.json") }
    private static var oldFile: URL { Shared.containerURL.appendingPathComponent("snapshot.json") }

    static func load() -> Snapshot? {
        try? FileManager.default.removeItem(at: oldFile)
        guard let data = try? Data(contentsOf: file) else { return nil }
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        guard let snapshot = try? d.decode(Snapshot.self, from: data) else { return nil }
        let owner: UUID?
        if let token = Token.load() { owner = token.loginID } else { owner = NeptunSession.load()?.loginID }
        return snapshot.ownerID == owner ? snapshot : nil
    }

    /// false: not written (the last good file stays, atomic writes leave no half file); the widget isn't updated then.
    @discardableResult func save(widget: Bool = true) -> Bool {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        do {
            if TestFault.cacheWrites { throw CocoaError(.fileWriteOutOfSpace) }
            try e.encode(self).write(to: Snapshot.file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        } catch {
            log.error("saving the cache failed: \(String(describing: error), privacy: .public)")
            return false
        }
        if widget { writeWidgetData() }
        return true
    }

    static func delete() {
        try? FileManager.default.removeItem(at: file)
        try? FileManager.default.removeItem(at: Shared.widgetFile)
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// Lessons in the form the widget and the Live Activity use.
    var widgetLessons: [WidgetLesson] {
        lessons.filter { $0.start < $0.end && !$0.isEvent && !HiddenLessons.shared.isHidden($0) }.sorted { $0.start < $1.start }.map {
            WidgetLesson(subject: $0.title, room: $0.room, start: $0.start, end: $0.end,
                         number: $0.number, cancelled: $0.cancelled, substituted: $0.substitute != nil)
        }
    }

    fileprivate func writeWidgetData() {
        let items = widgetLessons
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        try? e.encode(items).write(to: Shared.widgetFile, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        WidgetCenter.shared.reloadAllTimelines()
    }
}

extension Snapshot {
    /// Only the fields the first v2 builds (f87d6f8) didn't write may be missing; any other missing key is a broken file.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ownerID = try c.decodeIfPresent(UUID.self, forKey: .ownerID)
        courseListUnavailable = try c.decodeIfPresent(Bool.self, forKey: .courseListUnavailable)
        studentName = try c.decode(String.self, forKey: .studentName)
        schoolName = try c.decodeIfPresent(String.self, forKey: .schoolName)
        grades = try c.decode([Grade].self, forKey: .grades)
        lessons = try c.decode([Lesson].self, forKey: .lessons).filter { $0.isEvent || $0.start < $0.end }
        absences = try c.decode([Absence].self, forKey: .absences)
        homework = try c.decode([Homework].self, forKey: .homework)
        tests = try c.decode([AnnouncedTest].self, forKey: .tests)
        messageList = try c.decode([Message].self, forKey: .messageList)
        university = try c.decodeIfPresent(Bool.self, forKey: .university) ?? false
        courses = try c.decodeIfPresent([Grade].self, forKey: .courses) ?? []
        semesters = try c.decodeIfPresent([Semester].self, forKey: .semesters) ?? []
        exams = try c.decodeIfPresent([Exam].self, forKey: .exams) ?? []
        messageSources = try c.decode(Set<String>.self, forKey: .messageSources)
        classAverages = try c.decodeIfPresent([String: Double].self, forKey: .classAverages)
        messageBodies = try c.decodeIfPresent([String: String].self, forKey: .messageBodies)
        readMessageIDs = try c.decodeIfPresent(Set<String>.self, forKey: .readMessageIDs)
        starredMessageIDs = try c.decodeIfPresent(Set<String>.self, forKey: .starredMessageIDs)
        updated = try c.decodeIfPresent(Date.self, forKey: .updated)
        syncedWeeks = try c.decodeIfPresent(Set<Date>.self, forKey: .syncedWeeks) ?? []  // newer than any old file: download
        knownIDs = try c.decodeIfPresent([String: [String]].self, forKey: .knownIDs)
    }
}

/// Foreground and background downloads can finish out of order in the same app process.
@MainActor private enum SyncOrder {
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
            var disk = Snapshot.load() ?? data
            disk.keepBodies(from: data)
            disk.save(widget: false)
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

    init() {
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
        if !refresh, let c = otherTerms[semester.id] { return c }
        guard let neptun = provider as? NeptunProvider else { return [] }
        do {
            let account = Self.account
            let c = try await neptun.courses(term: NeptunTerm(value: semester.id, text: semester.name), old: data)
            guard Self.account == account else { return nil }  // another account's by now
            otherTerms[semester.id] = c
            return c
        } catch {
            log.error("term \(semester.id, privacy: .public) failed: \(String(describing: error), privacy: .public)")
            return nil
        }
    }
    private var otherTerms: [String: [Grade]] = [:]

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
            new.ownerID = data.ownerID
            let disk = Snapshot.load()
            new.keepBodies(from: disk)
            new.keepBaseline(from: disk ?? data)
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
            weeks[week] = w
            if error == Self.timetableError { error = nil }
            return w
        } catch _ where Self.account != account {
            return []  // the previous account's failure, expired login included, isn't this one's
        } catch _ where overtaken != nil {
            return overtaken ?? cached  // a newer answer stands, an expired login included: that one's session is good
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

// MARK: - Notifications (diff old snapshot vs new, like firka's NotificationDiffService)

enum Notifier {
    static let kinds: [(key: String, label: String)] = [
        ("notifyGrades", "Új jegyek"),
        ("notifyLessons", "Elmaradt órák, helyettesítések"),
        ("notifyHomework", "Házi feladatok, számonkérések"),
        ("notifyAbsences", "Hiányzások, késések"),
        ("notifyMessages", "Üzenetek, feljegyzések"),
    ]

    static func enabled(_ key: String) -> Bool { Pref.on(key) }

    /// What stops notifications from arriving at all, in words for the settings screen; nil if nothing does.
    static func blocker(auth: UNAuthorizationStatus, refresh: UIBackgroundRefreshStatus, lowPower: Bool) -> String? {
        if auth == .denied { return "Az értesítések ki vannak kapcsolva a Firkának az iOS Beállításokban." }
        if auth == .notDetermined { return "A Firka még nem kapott engedélyt értesítések küldésére." }
        if refresh != .available { return "A Háttérben frissítés ki van kapcsolva, így a Firka nem tud új jegyeket keresni, amíg nincs megnyitva." }
        if lowPower { return "Alacsony fogyasztású módban az iOS nem frissíti az appokat a háttérben." }
        return nil
    }

    struct Alert: Equatable {
        var id: String
        var title: String
        var lines: [String]
        /// A timetable change's day: tapping the notification opens the timetable there.
        var day: Date? = nil
    }

    #if DEBUG
    /// Tests: the alerts handed to iOS, in order.
    nonisolated(unsafe) static var sent: [Alert] = []
    #endif

    /// Background refresh only: in the foreground the user sees the changes on screen.
    static func post(old: Snapshot, new: Snapshot, server: Bool) {
        for a in toPost(old: old, new: new, server: server, enabled: enabled, surprise: Pref.on(Pref.surpriseGrades),
                        isHidden: HiddenLessons.shared.isHidden) {
            send(a)
        }
    }

    /// What the phone itself announces: nothing while the owner's server sends the notifications (ServerPush).
    static func toPost(old: Snapshot, new: Snapshot, server: Bool, enabled: (String) -> Bool, surprise: Bool,
                       isHidden: (Lesson) -> Bool) -> [Alert] {
        server ? [] : changes(old: old, new: new, now: Date(), enabled: enabled, surprise: surprise, isHidden: isHidden)
    }

    /// What's new between two syncs, as notifications. Pure, so the rules are testable.
    static func changes(old: Snapshot, new: Snapshot, now: Date, enabled: (String) -> Bool, surprise: Bool,
                        isHidden: (Lesson) -> Bool) -> [Alert] {
        // First sync after login: nothing to compare against, don't spam the whole year.
        guard old.updated != nil, old.studentName == new.studentName else { return [] }
        var out: [Alert] = []
        func add(_ id: String, _ one: String, _ many: (Int) -> String, _ lines: [String], day: Date? = nil) {
            if !lines.isEmpty { out.append(Alert(id: id, title: lines.count == 1 ? one : many(lines.count), lines: Array(lines.prefix(5)), day: day)) }
        }
        /// One notification per day, so its tap has one day to open.
        func byDay(_ ls: [Lesson]) -> [(day: Date, lessons: [Lesson])] {
            Dictionary(grouping: ls) { $0.start.startOfDay }.sorted { $0.key < $1.key }.map { ($0.key, $0.value) }
        }

        // a kind that came back empty after a stale session is compared with the ids it had (knownIDs)
        func diff<T: Identifiable>(_ kind: String, _ a: [T], _ b: [T]) -> [T] where T.ID == String {
            let seen = Set(a.map(\.id)).union(old.knownIDs?[kind] ?? [])
            return b.filter { !seen.contains($0.id) }
        }

        if enabled("notifyGrades") {
            // with surprise grades on, don't spoil the value in the notification
            add("grades", "Új jegy érkezett", { "\($0) új jegy érkezett" },
                diff("grades", old.grades, new.grades).map { "\($0.subject.name): \(surprise ? "új jegy" : $0.display)" })
            // the same grade with another value: the teacher corrected it
            let was = Dictionary(old.grades.map { ($0.id, $0.display) }, uniquingKeysWith: { a, _ in a })
            add("edited", "Módosult egy jegy", { "\($0) jegy módosult" }, new.grades.compactMap { g in
                guard let before = was[g.id], before != g.display else { return nil }
                return "\(g.subject.name): \(surprise ? "módosult" : "\(before) → \(g.display)")"
            })
        }
        if enabled("notifyLessons"), !old.lessons.isEmpty {
            let wasCancelled = Set(old.lessons.filter(\.cancelled).map(\.id))
            let wasSubst = Dictionary(old.lessons.map { ($0.id, $0.substitute) }, uniquingKeysWith: { a, _ in a })
            let future = new.lessons.filter { !$0.isEvent && $0.end > now && !isHidden($0) }
            for (day, ls) in byDay(future.filter { $0.cancelled && !wasCancelled.contains($0.id) }) {
                add("cancelled", "Elmaradt óra", { "\($0) elmaradt óra" }, ls.map { "\($0.title) – \($0.start.hu("EEEE HH:mm"))" }, day: day)
            }
            for (day, ls) in byDay(future.filter { !$0.cancelled && $0.substitute != nil && wasSubst[$0.id] != $0.substitute }) {
                add("substituted", "Helyettesítés", { "\($0) helyettesítés" },
                    ls.map { "\($0.title): \($0.substitute?.renamedTeacher ?? "") (\($0.start.hu("EEEE HH:mm")))" }, day: day)
            }
        }
        if enabled("notifyHomework") {
            add("homework", "Új házi feladat", { "\($0) új házi feladat" }, diff("homework", old.homework, new.homework).map { $0.subject.name })
            add("tests", "Új számonkérés", { "\($0) új számonkérés" },
                diff("tests", old.tests, new.tests).map { "\($0.subject.name): \($0.topic ?? $0.mode ?? "")" })
        }
        if enabled("notifyAbsences") {
            add("absences", "Új hiányzás/késés", { "\($0) új hiányzás/késés" },
                diff("absences", old.absences, new.absences).map { "\($0.subject.name): \($0.stateLabel)" })
            // KRÉTA keeps the absence and changes its state; unexcused is the one that matters
            let wasUnexcused = Dictionary(old.absences.map { ($0.id, $0.state == .unexcused) }, uniquingKeysWith: { a, _ in a })
            add("unexcused", "Igazolatlan lett", { "\($0) mulasztás igazolatlan lett" },
                new.absences.filter { $0.state == .unexcused && wasUnexcused[$0.id] == false }
                    .map { "\($0.subject.name): \($0.stateLabel)" })
        }
        if enabled("notifyMessages") {
            // A source's first list (e.g. the first sync with teacher messages) would otherwise announce years of them.
            let baseline = old.messages + new.messages.filter { !old.messageSources.contains($0.source) }
            add("messages", "Új üzenet", { "\($0) új üzenet" }, diff("messages", baseline, new.messages).map(\.title))
        }
        return out
    }

    private static func send(_ a: Alert) {
        #if DEBUG
        sent.append(a)
        #endif
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "\(a.id)-\(UUID().uuidString)", content: content(a), trigger: nil))
    }

    /// What iOS shows (internal for the tests).
    static func content(_ a: Alert) -> UNMutableNotificationContent {
        let c = UNMutableNotificationContent()
        c.title = a.title
        c.body = a.lines.joined(separator: "\n")
        c.sound = .default
        if let day = a.day { c.userInfo = ["url": AppTab.timetable(day: day).absoluteString] }  // the server's link (poll.mjs)
        return c
    }
}

// MARK: - Background refresh

enum Background {
    /// "$(APP_ID).refresh", from Info.plist (BGTaskSchedulerPermittedIdentifiers), so the two can't drift apart.
    static let id = (Bundle.main.object(forInfoDictionaryKey: "BGTaskSchedulerPermittedIdentifiers") as? [String])?.first ?? ""

    static func register() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: id, using: nil) { task in
            nonisolated(unsafe) let task = task  // iOS hands it to this handler alone
            schedule()
            let work = Task {
                let ok = await run()
                task.setTaskCompleted(success: ok)
            }
            task.expirationHandler = { work.cancel() }
        }
    }

    static func schedule() {
        let r = BGAppRefreshTaskRequest(identifier: id)
        // iOS decides the real timing; ask for the next lesson change so the Live Activity headline keeps up
        let next = Snapshot.load().flatMap { LessonLive.nextChange($0.widgetLessons) }
        r.earliestBeginDate = min(next ?? .distantFuture, Date().addingTimeInterval(15 * 60))
        try? BGTaskScheduler.shared.submit(r)
    }

    /// One background refresh (internal for the tests): download, alert, save for the app and the widget.
    /// - serverSends: whether the owner's server announces the news (its health); the tests hold its answer.
    @MainActor static func run(serverSends: @Sendable () async -> Bool = { await ServerPush.servesNow() }) async -> Bool {
        UserDefaults.standard.set(Date(), forKey: Pref.lastBackgroundRun)
        let account = AppStore.account, order = SyncOrder.begin()
        guard let provider = AppStore.savedProvider(), let old = Snapshot.load() else { return false }
        do {
            var new = try await provider.fetch(old: old)
            let server = await serverSends()
            // From here to the notifications nothing waits, so no other sync can save in between: the snapshot
            // compared with is the last one whose news went out (or was on screen). Expired by iOS, after a logout,
            // another login (the same account's too) or a newer sync: no effect at all; a later sync announces it.
            guard !Task.isCancelled, account == AppStore.account, SyncOrder.accepts(order) else { return false }
            let disk = Snapshot.load()
            new.ownerID = old.ownerID
            new.keepBodies(from: disk)
            new.keepBaseline(from: disk ?? old)
            guard new.save() else { return false }
            SyncOrder.commit(order)
            Notifier.post(old: disk ?? old, new: new, server: server)
            await LessonLive.sync(new.widgetLessons, canStart: false)
            return true
        } catch {
            log.error("background refresh failed: \(String(describing: error), privacy: .public)")
            // offline too: the activity can still be handed over to go at the last lesson's end; with the newest
            // lessons kept, and only if no newer sync landed meanwhile (it set the activity itself) and iOS didn't expire it
            if !Task.isCancelled, account == AppStore.account, SyncOrder.accepts(order), let latest = Snapshot.load() {
                await LessonLive.sync(latest.widgetLessons, canStart: false)
            }
            return false
        }
    }
}
