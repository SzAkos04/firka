import Foundation
import Observation

/// Notifications from the owner's server (server/push, NTFY_PUSH_PLAN.md): it polls KRÉTA every few minutes and
/// sends them through ntfy, much sooner than iOS runs the background refresh. The phone only tells it the settings.
/// The address comes from Config/Local.xcconfig (PUSH_SERVER); without one none of this shows.
/// The server knows the sender from Tailscale (tailnet only), so there is no password here.
enum ServerPush {
    static var base: URL? {
        #if DEBUG
        if let s = ProcessInfo.processInfo.environment["FIRKA_PUSH_SERVER"] { return URL(string: s) }  // tests
        #endif
        return (Bundle.main.object(forInfoDictionaryKey: "FirkaPushServer") as? String).flatMap { $0.isEmpty ? nil : URL(string: $0) }
    }

    /// The server sends the notifications: the phone's own ones stay off.
    static var active: Bool { isActive(configured: base != nil, switchedOn: UserDefaults.standard.bool(forKey: Pref.serverPush)) }
    static func isActive(configured: Bool, switchedOn: Bool) -> Bool {
        isActive(configured: configured, switchedOn: switchedOn, current: currentAccount, confirmed: confirmedAccount)
    }
    /// Only while the server confirmed it polls this phone's KRÉTA account: polling another (or a university account
    /// here, which it never polls) would leave this one with no notifications at all.
    static func isActive(configured: Bool, switchedOn: Bool, current: Prefs.Account?, confirmed: Prefs.Account?) -> Bool {
        configured && switchedOn && current != nil && current == confirmed
    }

    static var currentAccount: Prefs.Account? { Token.load().map { Prefs.Account(iss: $0.iss, user: $0.username) } }

    /// Set by a settings save the server took (it checks the account), cleared by one it refused as another account's.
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
        /// The KRÉTA account they're for: the server applies them only while it's that one (and refuses them after
        /// another login), so one account's names and hidden lessons never shape another's notifications.
        var account: Account?
        /// This app (a reinstall is another) and the save's number, counting on across restarts: the server keeps
        /// the newer of two saves even if an older one lands late (it timed out here, or the app restarted).
        var client: String?
        var version: Int?
        /// One installation writes an account's settings; another one takes over only when asked (its switch turned on),
        /// decided on the takeover generation the server had then (`basis`): one moved on since refuses it.
        var takeover: Bool?
        var basis: Int?

        struct Account: Codable, Equatable { var iss: String; var user: String }
    }

    static func current() -> Prefs {
        Prefs(kinds: Dictionary(uniqueKeysWithValues: Notifier.kinds.map { ($0.key, Notifier.enabled($0.key)) }),
              surprise: Pref.on(Pref.surpriseGrades), subjects: Renames.shared.subjects, teachers: Renames.shared.teachers,
              hidden: HiddenLessons.shared.rules, account: Token.load().map { Prefs.Account(iss: $0.iss, user: $0.username) })
    }

    static func upload(_ p: Prefs, to base: URL) async throws {
        var req = URLRequest(url: base.appendingPathComponent("api/prefs"), timeoutInterval: 15)
        req.httpMethod = "PUT"
        req.setValue("application/json", forHTTPHeaderField: "content-type")
        req.httpBody = try JSONEncoder().encode(p)
        _ = try await send(req)
    }

    /// Sends the settings when the server is switched on for a KRÉTA account; its answer confirms (or not) that it
    /// polls this account. Other failures only log and leave the last word (next time the app opens it goes again).
    /// The Settings switch: on, this phone takes over writing the settings (one save, kept until it's taken); off,
    /// nothing is pending and nothing is confirmed.
    static func toggled(on: Bool) {
        UserDefaults.standard.set(on, forKey: Pref.serverTakeover)  // a new intent: decided again on what the server says now
        UserDefaults.standard.removeObject(forKey: Pref.serverTakeoverBasis)
        UserDefaults.standard.removeObject(forKey: Pref.serverTakeoverVersion)
        UserDefaults.standard.removeObject(forKey: Pref.serverTakeoverPrefs)
        if !on { UserDefaults.standard.removeObject(forKey: Pref.serverConflict) }
    }

    /// Another installation's settings are the ones the server uses (it refused this phone's, 412).
    static var conflict: String? {
        UserDefaults.standard.bool(forKey: Pref.serverConflict)
            ? "A szerver egy másik telepítés beállításaival küldi az értesítéseket. Kapcsold ki, majd be a szerveres értesítéseket, hogy ez a telefon vegye át."
            : nil
    }

    @MainActor static func sync() async {
        guard UserDefaults.standard.bool(forKey: Pref.serverPush) else {  // switched off
            period += 1  // answers to saves of the on-period that just ended don't count any more
            confirmedAccount = nil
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

    /// Waits until no save is queued or out (tests: nothing of one test reaches the next).
    @MainActor static func idle() async { await queue?.value }

    /// One save at a time, so the server takes them in order (its last write is the latest choice); while one is
    /// out, only the newest waiting one goes next, with the settings as they are then.
    @MainActor static func sync(to base: URL) async { await enqueue(to: base).value }

    /// Queued now (the on-period and account it's asked in are taken here, not when its turn comes); when its turn
    /// comes it starts only if they still hold: switched off (or off and on), logged out or another account in the
    /// meantime, that period's save is over and no request goes. An answer already on its way is checked in `send`.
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

    /// Its answer counts only while the same account is in with the server still on since it went out
    /// (checked and written in one step on the main actor, no await between).
    @MainActor private static func send(to base: URL) async {
        let since = period
        var prefs = current()
        prefs.client = clientID
        let nextVersion = {
            let v = UserDefaults.standard.integer(forKey: Pref.serverVersion) + 1
            UserDefaults.standard.set(v, forKey: Pref.serverVersion)  // kept before it goes: a restart counts on
            return v
        }
        // A pending takeover is one operation: decided once on the generation the server says then, and sent again
        // as itself (same number, same basis, same settings) after a lost answer or a restart, never re-decided on its
        // own. The server takes a repeated number as already had, so a setting changed since goes after it (below).
        var takeover: (basis: Int, version: Int)?
        if UserDefaults.standard.bool(forKey: Pref.serverTakeover) {
            let pending = UserDefaults.standard.data(forKey: Pref.serverTakeoverPrefs).flatMap { try? JSONDecoder().decode(Prefs.self, from: $0) }
            if pending != nil, pending?.account != prefs.account {
                // another account logged in since: that account's operation is over, this one is decided anew
                for k in [Pref.serverTakeoverBasis, Pref.serverTakeoverVersion, Pref.serverTakeoverPrefs] { UserDefaults.standard.removeObject(forKey: k) }
            }
            if let basis = UserDefaults.standard.object(forKey: Pref.serverTakeoverBasis) as? Int,
               let version = UserDefaults.standard.object(forKey: Pref.serverTakeoverVersion) as? Int {
                takeover = (basis, version)
                if let pending { prefs = pending }
            } else {
                guard let st = try? await status(from: base) else { return }  // can't decide it yet: next time
                // switched off (or off and on: a new operation) while it was read: this one is over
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
            // another installation writes this account's settings: the server still polls this account (it sends the
            // notifications), so it's confirmed; not sent again on its own: taking over is the user's switch
            confirmed = .some(prefs.account)
            conflict = true
        } catch KretaError.http(409) {
            confirmed = .some(nil)  // it polls another account: this phone sends its own notifications again
        } catch {
            log.error("server prefs: \(String(describing: error), privacy: .public)")
            confirmed = nil  // no answer: the last word stands
        }
        guard let confirmed else { return }  // no answer (or a server from before takeovers): a takeover stays to do
        guard since == period, UserDefaults.standard.bool(forKey: Pref.serverPush), prefs.account == currentAccount else {
            confirmedAccount = nil  // switched off (and maybe on again), logged out or another account meanwhile
            return
        }
        confirmedAccount = confirmed
        if let conflict {
            UserDefaults.standard.set(conflict, forKey: Pref.serverConflict)
            // this takeover is answered: taken (204), or over because another one happened since (412); a newer
            // switch-on (another operation) is left as it is
            if let takeover, UserDefaults.standard.object(forKey: Pref.serverTakeoverVersion) as? Int == takeover.version {
                UserDefaults.standard.set(false, forKey: Pref.serverTakeover)
                UserDefaults.standard.removeObject(forKey: Pref.serverTakeoverPrefs)
                // taken with the settings it was decided with: what changed since goes now, as an ordinary newer save
                var now = current()
                (now.client, now.version, now.takeover, now.basis) = (prefs.client, prefs.version, prefs.takeover, prefs.basis)
                if !conflict, now != prefs { await send(to: base) }
            }
        }
    }

    /// A setting the server reads changed in Settings: it goes now (one save at a time, the newest last), not when
    /// Settings closes, so a poll meanwhile already uses it. Nil when nothing goes (no server, switched off, no KRÉTA login).
    @MainActor @discardableResult static func changed(base: URL? = base) -> Task<Void, Never>? {
        guard let base, UserDefaults.standard.bool(forKey: Pref.serverPush), currentAccount != nil else { return nil }
        return enqueue(to: base)
    }

    /// Settings' copy of the server's status: read when it opens (or the switch changes) and again once each of its
    /// saves is answered, since a setting can change the server's verdict (a category turned on whose source is down).
    /// Only the newest read lands: an older one answering late never overwrites it.
    @MainActor @Observable final class StatusReader {
        private(set) var status: Result<Status, Error>?
        private var latest = 0

        func reload(from base: URL, after save: Task<Void, Never>? = nil) async {
            latest += 1
            let ticket = latest
            await save?.value
            let read: Result<Status, Error>
            do { read = .success(try await ServerPush.status(from: base)) } catch { read = .failure(error) }
            if ticket == latest { status = read }
        }
    }

    /// Who sends the notifications right now, as Settings tells it, and what stops them when it's the phone (the
    /// fallback while the server can't: then the phone's own permission and background refresh matter again).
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
        /// The KRÉTA account it polls, and its takeover generation (what a switch-on decides a takeover on).
        var account: Prefs.Account?
        var generation: Int?
        /// It polled the login it holds now well within the hour (nil: a server from before it said so).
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

        /// It polled well lately for the login it holds now, and that's `current`'s account (see servesNow).
        func serves(_ current: Prefs.Account?) -> Bool { healthy == true && loggedIn && account != nil && account == current }

        /// It polls another account than the phone's: told in Settings.
        func note(current: Prefs.Account?) -> String? {
            guard loggedIn, let account, account != current else { return nil }
            return "A szerver egy másik KRÉTA-fiókot figyel, ezért ezen a telefonon a Firka küldi az értesítéseket. Jelentkeztesd be a szervert ugyanabba a fiókba."
        }
    }

    /// The server sends the notifications right now: in charge, and its status says it polled KRÉTA well lately for
    /// the login it holds now, and that login is this phone's account. One answer says both (read together on the
    /// server): a login between two requests could pair another account's good poll with this one. Down, unreachable,
    /// another account or no verdict, the phone announces again, so nothing is lost; a double while it comes back is
    /// the price. The confirmation is only renewed by a settings save, so this is checked every time.
    static func servesNow(base: URL? = base, active: Bool = active) async -> Bool {
        guard active, let base, let st = try? await status(from: base, timeout: 8) else { return false }
        return st.serves(currentAccount)
    }

    static func status(from base: URL, timeout: TimeInterval = 15) async throws -> Status {
        try JSONDecoder().decode(Status.self, from: try await send(URLRequest(url: base.appendingPathComponent("api/status"), timeoutInterval: timeout)))
    }
}
