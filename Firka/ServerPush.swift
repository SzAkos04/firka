import Foundation
import Observation

/// Notifications from the owner's server (server/push): it polls KRÉTA every few minutes and sends them through ntfy.
/// The address is PUSH_SERVER in Config/Local.xcconfig; without one none of this shows.
/// The server knows the sender from Tailscale (tailnet only), so there is no password here.
enum ServerPush {
    static var base: URL? {
        #if DEBUG
        if let s = ProcessInfo.processInfo.environment["FIRKA_PUSH_SERVER"] { return URL(string: s) }  // tests
        if FirkaApp.underUnitTests { return nil }  // never the owner's real server
        #endif
        return (Bundle.main.object(forInfoDictionaryKey: "FirkaPushServer") as? String).flatMap { $0.isEmpty ? nil : URL(string: $0) }
    }

    /// The server sends the notifications, so the phone's own stay off.
    static var active: Bool { isActive(configured: base != nil, switchedOn: UserDefaults.standard.bool(forKey: Pref.serverPush)) }
    static func isActive(configured: Bool, switchedOn: Bool) -> Bool {
        isActive(configured: configured, switchedOn: switchedOn, current: currentAccount, confirmed: confirmedAccount)
    }
    /// Only while the server confirmed it polls this phone's KRÉTA account.
    static func isActive(configured: Bool, switchedOn: Bool, current: Prefs.Account?, confirmed: Prefs.Account?) -> Bool {
        configured && switchedOn && current != nil && current == confirmed
    }

    static var currentAccount: Prefs.Account? {
        #if DEBUG
        if DemoServer.shared != nil { return DemoServer.account }  // the demo has no login
        #endif
        return Token.load().map { Prefs.Account(iss: $0.iss, user: $0.username) }
    }

    /// Set when the server accepts a settings save, cleared when it refuses one as another account's.
    static var confirmedAccount: Prefs.Account? {
        get { Pref.json(Prefs.Account.self, Pref.serverAccount) }
        set { Pref.setJSON(newValue, Pref.serverAccount) }
    }

    /// The settings that shape the notifications, as server/push/poll.mjs reads them.
    struct Prefs: Codable, Equatable {
        var kinds: [String: Bool]
        var surprise: Bool
        var subjects: [String: String]
        var teachers: [String: String]
        var hidden: [HideRule]
        /// The KRÉTA account they're for: the server ignores them for any other.
        var account: Account?
        /// This installation and the save's number: the server keeps the newer of two saves even if the older lands late.
        var client: String?
        var version: Int?
        /// Taking over from another installation, decided on the server's takeover generation (`basis`).
        var takeover: Bool?
        var basis: Int?
        /// The server is to keep quiet. Only ever sent, as true, to a server that says it knows it (`Status.canPause`):
        /// an older one refuses a save with an unknown field. A save without it resumes.
        var paused: Bool?

        struct Account: Codable, Equatable { var iss: String; var user: String }
    }

    static func current() -> Prefs {
        Prefs(kinds: Dictionary(uniqueKeysWithValues: Notifier.kinds.map { ($0.key, Pref.on($0.key)) }),
              surprise: Pref.on(Pref.surpriseGrades), subjects: Renames.shared.subjects, teachers: Renames.shared.teachers,
              hidden: HiddenLessons.shared.rules, account: currentAccount)
    }

    /// Taken only with the server's 204: any other 2xx (a proxy's page, a 202) is no acknowledgement, an error like
    /// no answer at all; 409 and 412 keep their meaning (send).
    static func upload(_ p: Prefs, to base: URL) async throws {
        #if DEBUG
        if let demo = DemoServer.shared { return try demo.take(p) }
        #endif
        var req = URLRequest(url: base.appendingPathComponent("api/prefs"), timeoutInterval: 15)
        req.httpMethod = "PUT"
        req.setValue("application/json", forHTTPHeaderField: "content-type")
        req.httpBody = try JSONEncoder().encode(p)
        let (_, resp) = try await URLSession.shared.data(for: req)
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 204 else { throw KretaError.http(status) }
    }

    /// The Settings switch. On: send the settings, this phone takes over writing them. Off: nothing pending or confirmed.
    static func toggled(on: Bool) {
        UserDefaults.standard.set(on, forKey: Pref.serverTakeover)  // a new intent, decided on what the server says now
        for k in [Pref.serverTakeoverBasis, Pref.serverTakeoverVersion, Pref.serverTakeoverPrefs, Pref.serverPause, Pref.serverUnsent] {
            UserDefaults.standard.removeObject(forKey: k)
        }
        if !on { UserDefaults.standard.removeObject(forKey: Pref.serverConflict) }
    }

    /// The account a pause is still to be sent for; it goes with the login (`toggled`), so no other account inherits it.
    private(set) static var pausing: Prefs.Account? {
        get { Pref.json(Prefs.Account.self, Pref.serverPause) }
        set { Pref.setJSON(newValue, Pref.serverPause) }
    }

    /// Settings' switch, at once (quick off/on/off stays in order). On: one takeover save, and the status is read when it's
    /// answered: the server's health depends on the settings it has, and the answer sets the confirmed account and
    /// the conflict, which no view observes; the new status is what redraws them. Off: the on-period ends and
    /// the server is asked to pause.
    @MainActor @discardableResult static func switched(on: Bool, base: URL?, reader: StatusReader) -> Task<Void, Never>? {
        defer { brought = nil }
        if let brought, brought == (AppStore.account, on) { return nil }
        toggled(on: on)
        guard on else { endPeriod(); return pause(base: base, reader: reader) }
        guard let base else { return nil }
        let save = changed(base: base)
        return Task { await reader.reload(from: base, after: save) }
    }

    /// Asks the server to stop sending for this account; kept until it answers (`retryPause`). The phone sends its own
    /// meanwhile, whatever the answer.
    @MainActor @discardableResult static func pause(base: URL?, reader: StatusReader) -> Task<Void, Never>? {
        guard let base, let account = currentAccount else { return nil }
        pausing = account
        let save = enqueue(to: base, pause: true)
        return Task { await reader.reload(from: base, after: save) }
    }

    /// A pause that got no answer yet, again (the app opened or left, Settings).
    @MainActor static func retryPause(to base: URL) async {
        guard !UserDefaults.standard.bool(forKey: Pref.serverPush), pausing != nil else { return }
        await enqueue(to: base, pause: true).value
    }

    /// Answers to saves of the on-period that just ended don't count any more.
    @MainActor private static func endPeriod() {
        period += 1
        confirmedAccount = nil
    }

    /// Another installation's settings are the ones the server uses (it refused this phone's, 412).
    static var conflict: String? { UserDefaults.standard.bool(forKey: Pref.serverConflict) ? conflictText : nil }
    private static let conflictText = "Egy másik telepítés beállításai vannak érvényben. Kapcsold ki és be a szerveres értesítéseket, hogy ez a telefon vegye át."

    @MainActor static func sync() async {
        guard UserDefaults.standard.bool(forKey: Pref.serverPush) else {
            endPeriod()
            if let base { await retryPause(to: base) }
            return
        }
        guard let base, currentAccount != nil else { return }
        await sync(to: base)
    }

    @MainActor private static var clientID: String {
        if let id = UserDefaults.standard.string(forKey: Pref.serverClient) { return id }
        let id = UUID().uuidString
        UserDefaults.standard.set(id, forKey: Pref.serverClient)
        return id
    }

    @MainActor private static var queue: Task<Void, Never>?
    @MainActor private static var wanted = 0, period = 0, changes = 0
    /// What the switch reads since another account's settings came: its own change to that is no tap.
    @MainActor private static var brought: (account: String?, on: Bool)?

    /// Another account's settings are in place: what is under way for the previous one no longer counts. A takeover or pause
    /// it still has to send was parked with it, and goes when it's back.
    @MainActor static func accountChanged() {
        (period, changes) = (period + 1, changes + 1)
        brought = (AppStore.account, UserDefaults.standard.bool(forKey: Pref.serverPush))
    }

    /// The newest save queued or in flight: a status read waits for it.
    @MainActor static var saving: Task<Void, Never>? { queue }

    /// One save at a time, in order; while one is out, only the newest waiting one goes next.
    @MainActor static func sync(to base: URL) async { await enqueue(to: base).value }

    /// The on-period and account are taken now; when its turn comes it's dropped if either changed. A pause: if the switch
    /// is on again.
    @MainActor private static func enqueue(to base: URL, pause: Bool = false) -> Task<Void, Never> {
        wanted += 1
        let mine = wanted, previous = queue, since = period, account = currentAccount
        let task = Task { @MainActor in
            await previous?.value
            guard mine == wanted else { return }  // a newer save waits behind this one: it sends the latest
            guard account != nil, account == currentAccount else { return }
            if pause { return await sendPause(to: base) }
            guard since == period, UserDefaults.standard.bool(forKey: Pref.serverPush) else { return }
            await send(to: base)
        }
        queue = task
        return task
    }

    /// The number of the next save, kept before it goes: a restart counts on.
    private static func nextVersion() -> Int {
        let v = UserDefaults.standard.integer(forKey: Pref.serverVersion) + 1
        UserDefaults.standard.set(v, forKey: Pref.serverVersion)
        return v
    }

    /// An ordinary save saying "paused", with a new number: anything older of this phone landing late changes nothing.
    /// No answer, a server not signed in or one from before the pause: kept for the next try. Another installation in
    /// charge (412) or another account: not this phone's to pause.
    @MainActor private static func sendPause(to base: URL) async {
        let account = currentAccount
        let wanted = { !UserDefaults.standard.bool(forKey: Pref.serverPush) && pausing != nil && pausing == account && account == currentAccount }
        guard wanted(), let st = try? await status(from: base), wanted(), st.loggedIn else { return }
        guard st.account == account else { pausing = nil; return }
        guard st.canPause else { return }
        var prefs = current()
        (prefs.client, prefs.version, prefs.paused) = (clientID, nextVersion(), true)
        do {
            try await upload(prefs, to: base)
            guard wanted() else { return }
            pausing = nil
            UserDefaults.standard.set(false, forKey: Pref.serverConflict)
        } catch KretaError.http(412) {
            guard wanted() else { return }
            pausing = nil
            UserDefaults.standard.set(true, forKey: Pref.serverConflict)
        } catch {
            log.error("server pause: \(logSummary(error), privacy: .public)")
        }
    }

    /// The answer counts only if the account and the on-period are still the same (checked with no await between).
    @MainActor private static func send(to base: URL) async {
        let since = period, login = changes
        var prefs = current()
        prefs.client = clientID
        // A pending takeover is decided once and resent unchanged after a lost answer or a restart; the server treats
        // a repeated number as already applied, so newer changes go after it (below).
        var takeover: (basis: Int, version: Int)?
        if UserDefaults.standard.bool(forKey: Pref.serverTakeover) {
            let pending = Pref.json(Prefs.self, Pref.serverTakeoverPrefs)
            if pending != nil, pending?.account != prefs.account {
                // another account logged in since: decide anew
                for k in [Pref.serverTakeoverBasis, Pref.serverTakeoverVersion, Pref.serverTakeoverPrefs] { UserDefaults.standard.removeObject(forKey: k) }
            }
            if let basis = UserDefaults.standard.object(forKey: Pref.serverTakeoverBasis) as? Int,
               let version = UserDefaults.standard.object(forKey: Pref.serverTakeoverVersion) as? Int {
                takeover = (basis, version)
                if let pending { prefs = pending }
            } else {
                guard let st = try? await status(from: base) else { return }  // can't decide it yet: next time
                // switched off (or off and on) meanwhile: this one is over
                guard since == period, UserDefaults.standard.bool(forKey: Pref.serverPush),
                      UserDefaults.standard.bool(forKey: Pref.serverTakeover) else { return }
                takeover = (st.generation ?? 0, nextVersion())
                UserDefaults.standard.set(takeover!.basis, forKey: Pref.serverTakeoverBasis)
                UserDefaults.standard.set(takeover!.version, forKey: Pref.serverTakeoverVersion)
            }
        }
        prefs.version = takeover?.version ?? nextVersion()
        prefs.takeover = takeover.map { _ in true }
        prefs.basis = takeover?.basis
        if takeover != nil { Pref.setJSON(prefs, Pref.serverTakeoverPrefs) }
        let confirmed: Prefs.Account??
        var conflict: Bool?
        do {
            try await upload(prefs, to: base)
            confirmed = .some(prefs.account)
            conflict = false
        } catch KretaError.http(412) {
            // another installation writes this account's settings: still confirmed; only the switch takes over
            confirmed = .some(prefs.account)
            conflict = true
        } catch KretaError.http(409) {
            confirmed = .some(nil)  // it polls another account: this phone sends its own notifications again
        } catch {
            log.error("server prefs: \(logSummary(error), privacy: .public)")
            confirmed = nil  // no answer: the last word stands
        }
        guard login == changes else { return }  // the settings are another account's
        if since == period, UserDefaults.standard.bool(forKey: Pref.serverPush) { UserDefaults.standard.set(confirmed == nil, forKey: Pref.serverUnsent) }
        guard let confirmed else { return }  // no answer: the takeover is still to do
        guard since == period, UserDefaults.standard.bool(forKey: Pref.serverPush), prefs.account == currentAccount else {
            confirmedAccount = nil  // switched off (and maybe on again), logged out or another account meanwhile
            return
        }
        confirmedAccount = confirmed
        if let conflict {
            UserDefaults.standard.set(conflict, forKey: Pref.serverConflict)
            // this takeover is answered (204 taken, 412 superseded); a newer switch-on is left alone
            if let takeover, UserDefaults.standard.object(forKey: Pref.serverTakeoverVersion) as? Int == takeover.version {
                UserDefaults.standard.set(false, forKey: Pref.serverTakeover)
                UserDefaults.standard.removeObject(forKey: Pref.serverTakeoverPrefs)
                // taken: what changed since goes now as a normal save
                var now = current()
                (now.client, now.version, now.takeover, now.basis) = (prefs.client, prefs.version, prefs.takeover, prefs.basis)
                if !conflict, now != prefs { await send(to: base) }
            }
        }
    }

    /// A setting the server reads changed: send it now, not when Settings closes. Nil when nothing goes.
    @MainActor @discardableResult static func changed(base: URL? = base) -> Task<Void, Never>? {
        guard let base, UserDefaults.standard.bool(forKey: Pref.serverPush), currentAccount != nil else { return nil }
        return enqueue(to: base)
    }

    /// Settings' copy of the server status, re-read after each answered save; an older read never overwrites a newer.
    @MainActor @Observable final class StatusReader {
        private(set) var status: Result<Status, Error>?
        private var latest = 0

        func reload(from base: URL, after save: Task<Void, Never>? = nil) async {
            latest += 1
            let ticket = latest
            await save?.value
            let read: Result<Status, Error>
            do { read = .success(try await ServerPush.status(from: base)) } catch { read = .failure(error) }
            // only the newest read counts (an older one landing late changes nothing)
            guard ticket == latest else { return }
            status = read
        }
    }

    /// Who sends the notifications now and, when it's the phone, what stops them.
    struct Delivery: Equatable {
        var byServer: Bool
        var blocker: String?
        var mode: String { byServer ? "a szerver (ntfy)" : "ez a telefon" }
    }
    static func delivery(active: Bool, status: Status?, current: Prefs.Account?, blocker: String?) -> Delivery {
        active && status?.serves(current) == true ? Delivery(byServer: true, blocker: nil) : Delivery(byServer: false, blocker: blocker)
    }

    /// What Settings says of the server when there is something to say, in one line, and what helps.
    struct Notice: Equatable {
        enum Action { case retry, pause }
        var text: String
        var action: Action?
    }

    /// The switch on: what keeps the server from sending (the phone sends then); nil while all is well or not read yet.
    static func notice(_ status: Result<Status, Error>?, current: Prefs.Account?, conflict: Bool, unsent: Bool) -> Notice? {
        switch status {
        case nil: return nil
        case .failure(KretaError.http(403)): return Notice(text: "A szerver nem ettől a Tailscale-fióktól fogad beállításokat.")
        case .failure: return Notice(text: "A szerver nem érhető el. Ellenőrizd, hogy be van-e kapcsolva a Tailscale.", action: .retry)
        case .success(let st):
            if conflict { return Notice(text: conflictText) }
            if let other = st.note(current: current) { return Notice(text: other) }
            if !st.loggedIn { return Notice(text: "A szerver nincs bejelentkezve a KRÉTÁ-ba. Amíg nem jelentkezteted be, a telefon értesít.") }
            if st.paused == true { return Notice(text: "A szerveres értesítések szünetelnek. Kapcsold ki és be őket a folytatáshoz.") }
            if unsent { return Notice(text: "A beállításokat nem sikerült elküldeni a szervernek.", action: .retry) }
            if st.healthy == true { return nil }
            let why = switch st.state {
            case "expired": "A szerver bejelentkezése lejárt. Jelentkeztesd be újra a KRÉTÁ-ba."
            case "starting": "A szerver most indult, még nem ellenőrizte a KRÉTÁ-t."
            case "partial": "A szerver nem kapott meg minden adatot a KRÉTÁ-ból."
            case "undelivered": "A szerver nem tudott elküldeni egy értesítést az ntfy-nak."
            default: "A szerver nem tudta ellenőrizni a KRÉTÁ-t."
            }
            return Notice(text: why + " Addig a telefon értesít.")
        }
    }

    /// The switch off: why the server isn't paused, when this phone asked for it or could, or that it's signed out
    /// (a session that expired while paused ends there; expiry is said only when the server says it). What can't be
    /// confirmed as paused keeps the standing warning too (`offWarning`).
    static func offNotice(_ status: Result<Status, Error>?, current: Prefs.Account?, conflict: Bool, pausing: Bool) -> Notice? {
        switch status {
        case nil: return nil
        case .failure: return pausing ? Notice(text: "A szerveres értesítéseket nem sikerült kikapcsolni: a szerver nem érhető el.", action: .retry) : nil
        case .success(let st):
            if !st.loggedIn { return Notice(text: "A szerver nincs bejelentkezve a KRÉTÁ-ba. Jelentkeztesd be újra.") }
            if let other = st.account, let current, other != current { return Notice(text: "A szerver egy másik KRÉTA-fiókot figyel, ezért innen nem szüneteltethető.") }
            guard st.polls(current), st.paused != true, st.canPause else { return nil }
            if conflict { return Notice(text: "A szervert egy másik telepítés kezeli. Kapcsold be, majd ki a szerveres értesítéseket, hogy innen is szüneteltethesd.") }
            if st.state == "expired" { return Notice(text: "A szerver bejelentkezése lejárt. Jelentkeztesd be újra a KRÉTÁ-ba.", action: pausing ? .retry : nil) }
            return pausing ? Notice(text: "A szerveres értesítéseket nem sikerült kikapcsolni.", action: .retry)
                : Notice(text: "A szerver továbbra is értesít.", action: .pause)
        }
    }

    /// Whether Settings, opening, asks the server how it is: with the switch off only for a signed-in account's sake.
    static func asksStatus(on: Bool, current: Prefs.Account?) -> Bool { on || current != nil }

    /// The switch off: Settings' standing warning until the server itself says it's paused, true for what is
    /// known of it: one from before the pause can only be stopped there, a signed-out one sends nothing for now.
    static func offWarning(_ status: Result<Status, Error>?, current: Prefs.Account?) -> String? {
        if case .success(let st) = status {
            if st.isPaused(current) { return nil }
            if !st.loggedIn { return "A szerver most nem értesít, de újra bejelentkeztetve ismét küldhet értesítéseket az ntfy appban." }
            if !st.canPause {
                return "A szerveres értesítések kikapcsolása csak ezt a telefont érinti: a szervered a korábban elküldött beállításokkal (meglepetésjegyek is) tovább értesíthet az ntfy appban. Ezt a szerveren vagy az ntfy-feliratkozás törlésével állíthatod le."
            }
        }
        return "A szerver továbbra is küldhet értesítéseket az ntfy appban a legutóbbi beállításokkal (meglepetésjegyek is)."
    }

    /// Settings' test button: the server sends one notification through ntfy.
    static func sendTest(to base: URL) async throws {
        #if DEBUG
        if DemoServer.shared != nil { return }
        #endif
        var req = URLRequest(url: base.appendingPathComponent("api/test"), timeoutInterval: 15)
        req.httpMethod = "POST"
        _ = try await send(req)
    }

    /// The body of a 2xx answer; anything else is an error.
    private static func send(_ req: URLRequest) async throws -> Data {
        let (data, resp) = try await URLSession.shared.data(for: req)
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else { throw KretaError.http(status) }
        return data
    }

    struct Status: Decodable {
        var loggedIn: Bool
        /// The KRÉTA account it polls, and its takeover generation.
        var account: Prefs.Account?
        var generation: Int?
        /// It polled its current login within the hour (nil: an older server).
        var healthy: Bool?
        /// Its last full check of KRÉTA: not a failed or a partial one.
        var lastOk: Date?
        /// What it's doing, for `notice` (poll.mjs `condition`), and whether it's paused; nil: an older server.
        var state: String?
        var paused: Bool?
        /// What its settings API takes beyond the first shape.
        var features: [String]?
        var canPause: Bool { features?.contains("pause") == true }

        enum CodingKeys: CodingKey { case loggedIn, account, generation, healthy, lastOk, state, paused, features }
        init(from d: Decoder) throws {
            let c = try d.container(keyedBy: CodingKeys.self)
            loggedIn = try c.decode(Bool.self, forKey: .loggedIn)
            account = try? c.decodeIfPresent(Prefs.Account.self, forKey: .account)
            generation = try? c.decodeIfPresent(Int.self, forKey: .generation)
            healthy = try? c.decodeIfPresent(Bool.self, forKey: .healthy)
            lastOk = (try? c.decodeIfPresent(String.self, forKey: .lastOk)).flatMap { $0.flatMap(Kreta.parseDate) }
            state = try? c.decodeIfPresent(String.self, forKey: .state)
            paused = try? c.decodeIfPresent(Bool.self, forKey: .paused)
            features = try? c.decodeIfPresent([String].self, forKey: .features)
        }

        /// Healthy, and polling `current`'s account.
        func serves(_ current: Prefs.Account?) -> Bool { healthy == true && paused != true && polls(current) }
        func polls(_ current: Prefs.Account?) -> Bool { loggedIn && account != nil && account == current }
        /// It says itself that it's paused for `current`: only then does Settings say so.
        func isPaused(_ current: Prefs.Account?) -> Bool { paused == true && polls(current) }

        /// Set when it polls an account other than the phone's.
        func note(current: Prefs.Account?) -> String? {
            guard loggedIn, let account, account != current else { return nil }
            return "A szerver egy másik KRÉTA-fiókot figyel, ezért most a Firka értesít. Jelentkeztesd be a szervert ebbe a fiókba."
        }
    }

    /// Whether the server sends the notifications right now: in charge, healthy and polling this phone's account, all
    /// from one status answer, and it has this phone's last settings (a kind switched on may not
    /// have reached it). Otherwise the phone notifies itself: a possible double beats a missed one.
    static func servesNow(base: URL? = base, active: Bool = active) async -> Bool {
        guard active, !UserDefaults.standard.bool(forKey: Pref.serverUnsent), let base, let st = try? await status(from: base, timeout: 8) else { return false }
        return st.serves(currentAccount)
    }

    static func status(from base: URL, timeout: TimeInterval = 15) async throws -> Status {
        #if DEBUG
        if let demo = DemoServer.shared { return try demo.status() }
        #endif
        return try JSONDecoder().decode(Status.self, from: try await send(URLRequest(url: base.appendingPathComponent("api/status"), timeoutInterval: timeout)))
    }
}
