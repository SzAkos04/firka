import Foundation
import Observation

/// Notifications from the owner's server (server/push): it polls KRÉTA every few minutes and sends them through ntfy.
/// The address is PUSH_SERVER in Config/Local.xcconfig; without one none of this shows.
/// The server knows the sender from Tailscale (tailnet only), so there is no password here.
enum ServerPush {
    static var base: URL? {
        #if DEBUG
        if let s = ProcessInfo.processInfo.environment["FIRKA_PUSH_SERVER"] { return URL(string: s) }  // tests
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

    static var currentAccount: Prefs.Account? { Token.load().map { Prefs.Account(iss: $0.iss, user: $0.username) } }

    /// Set when the server accepts a settings save, cleared when it refuses one as another account's.
    static var confirmedAccount: Prefs.Account? {
        get { UserDefaults.standard.data(forKey: Pref.serverAccount).flatMap { try? JSONDecoder().decode(Prefs.Account.self, from: $0) } }
        set { UserDefaults.standard.set(newValue.flatMap { try? JSONEncoder().encode($0) }, forKey: Pref.serverAccount) }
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

        struct Account: Codable, Equatable { var iss: String; var user: String }
    }


    static func current() -> Prefs {
        Prefs(kinds: Dictionary(uniqueKeysWithValues: Notifier.kinds.map { ($0.key, Notifier.enabled($0.key)) }),
              surprise: Pref.on(Pref.surpriseGrades), subjects: Renames.shared.subjects, teachers: Renames.shared.teachers,
              hidden: HiddenLessons.shared.rules, account: Token.load().map { Prefs.Account(iss: $0.iss, user: $0.username) })
    }

    /// Taken only with the server's 204: any other 2xx (a proxy's page, a 202) is no acknowledgement, an error like
    /// no answer at all; 409 and 412 keep their meaning (send).
    static func upload(_ p: Prefs, to base: URL) async throws {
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
        UserDefaults.standard.removeObject(forKey: Pref.serverTakeoverBasis)
        UserDefaults.standard.removeObject(forKey: Pref.serverTakeoverVersion)
        UserDefaults.standard.removeObject(forKey: Pref.serverTakeoverPrefs)
        if !on { UserDefaults.standard.removeObject(forKey: Pref.serverConflict) }
    }

    /// Settings' switch, at once (quick off/on/off stays in order). On: one takeover save, and the status is read when it's
    /// answered (#200): the server's health depends on the settings it has, and the answer sets the confirmed account and
    /// the conflict, which no view observes; the new status is what redraws them. Off: the on-period ends.
    @MainActor @discardableResult static func switched(on: Bool, base: URL?, reader: StatusReader) -> Task<Void, Never>? {
        toggled(on: on)
        guard on else { endPeriod(); return nil }
        guard let base else { return nil }
        let save = changed(base: base)
        return Task { await reader.reload(from: base, after: save) }
    }

    /// Answers to saves of the on-period that just ended don't count any more.
    @MainActor private static func endPeriod() {
        period += 1
        confirmedAccount = nil
    }

    /// Another installation's settings are the ones the server uses (it refused this phone's, 412).
    static var conflict: String? {
        UserDefaults.standard.bool(forKey: Pref.serverConflict)
            ? "Egy másik telepítés beállításai vannak érvényben. Kapcsold ki és be a szerveres értesítéseket, hogy ez a telefon vegye át."
            : nil
    }

    @MainActor static func sync() async {
        guard UserDefaults.standard.bool(forKey: Pref.serverPush) else {
            endPeriod()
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
    @MainActor private static var wanted = 0, period = 0

    /// The newest save queued or in flight: a status read waits for it.
    @MainActor static var saving: Task<Void, Never>? { queue }

    /// Waits until no save is queued or in flight (tests).
    @MainActor static func idle() async { await queue?.value }

    /// One save at a time, in order; while one is out, only the newest waiting one goes next.
    @MainActor static func sync(to base: URL) async { await enqueue(to: base).value }

    /// The on-period and account are taken now; when its turn comes it's dropped if either changed.
    @MainActor private static func enqueue(to base: URL) -> Task<Void, Never> {
        wanted += 1
        let mine = wanted, previous = queue, since = period, account = currentAccount
        let task = Task { @MainActor in
            await previous?.value
            guard mine == wanted else { return }  // a newer save waits behind this one: it sends the latest
            guard since == period, UserDefaults.standard.bool(forKey: Pref.serverPush), account != nil, account == currentAccount else { return }
            await send(to: base)
        }
        queue = task
        return task
    }

    /// The answer counts only if the account and the on-period are still the same (checked with no await between).
    @MainActor private static func send(to base: URL) async {
        let since = period
        var prefs = current()
        prefs.client = clientID
        let nextVersion = {
            let v = UserDefaults.standard.integer(forKey: Pref.serverVersion) + 1
            UserDefaults.standard.set(v, forKey: Pref.serverVersion)  // kept before it goes: a restart counts on
            return v
        }
        // A pending takeover is decided once and resent unchanged after a lost answer or a restart; the server treats
        // a repeated number as already applied, so newer changes go after it (below).
        var takeover: (basis: Int, version: Int)?
        if UserDefaults.standard.bool(forKey: Pref.serverTakeover) {
            let pending = UserDefaults.standard.data(forKey: Pref.serverTakeoverPrefs).flatMap { try? JSONDecoder().decode(Prefs.self, from: $0) }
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
        if takeover != nil { UserDefaults.standard.set(try? JSONEncoder().encode(prefs), forKey: Pref.serverTakeoverPrefs) }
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
    struct Delivery: Equatable { var mode: String; var blocker: String? }
    static func delivery(active: Bool, status: Status?, current: Prefs.Account?, blocker: String?) -> Delivery {
        active && status?.serves(current) == true ? Delivery(mode: "a szerver (ntfy)", blocker: nil) : Delivery(mode: "ez a telefon", blocker: blocker)
    }

    /// Settings' test button: the server sends one notification through ntfy.
    static func sendTest(to base: URL) async throws {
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
        var lastPoll: Date?
        var result: String?
        var loggedIn: Bool
        /// The KRÉTA account it polls, and its takeover generation.
        var account: Prefs.Account?
        var generation: Int?
        /// It polled its current login within the hour (nil: an older server).
        var healthy: Bool?

        enum CodingKeys: CodingKey { case lastPoll, result, loggedIn, account, generation, healthy }
        init(from d: Decoder) throws {
            let c = try d.container(keyedBy: CodingKeys.self)
            lastPoll = try c.decodeIfPresent(String.self, forKey: .lastPoll).flatMap(Kreta.parseDate)
            result = try c.decodeIfPresent(String.self, forKey: .result)
            loggedIn = try c.decode(Bool.self, forKey: .loggedIn)
            account = try? c.decodeIfPresent(Prefs.Account.self, forKey: .account)
            generation = try? c.decodeIfPresent(Int.self, forKey: .generation)
            healthy = try? c.decodeIfPresent(Bool.self, forKey: .healthy)
        }

        /// Healthy, and polling `current`'s account.
        func serves(_ current: Prefs.Account?) -> Bool { healthy == true && loggedIn && account != nil && account == current }

        /// Set when it polls an account other than the phone's.
        func note(current: Prefs.Account?) -> String? {
            guard loggedIn, let account, account != current else { return nil }
            return "A szerver egy másik KRÉTA-fiókot figyel, ezért most a Firka értesít. Jelentkeztesd be a szervert ebbe a fiókba."
        }
    }

    /// Whether the server sends the notifications right now: in charge, healthy and polling this phone's account, all
    /// from one status answer. Otherwise the phone notifies itself: a possible double beats a missed one.
    static func servesNow(base: URL? = base, active: Bool = active) async -> Bool {
        guard active, let base, let st = try? await status(from: base, timeout: 8) else { return false }
        return st.serves(currentAccount)
    }

    static func status(from base: URL, timeout: TimeInterval = 15) async throws -> Status {
        try JSONDecoder().decode(Status.self, from: try await send(URLRequest(url: base.appendingPathComponent("api/status"), timeoutInterval: timeout)))
    }
}
