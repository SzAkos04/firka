import Foundation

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
    @MainActor static func sync() async {
        guard UserDefaults.standard.bool(forKey: Pref.serverPush) else { confirmedAccount = nil; return }  // switched off
        guard let base, currentAccount != nil else { return }
        await sync(to: base)
    }

    @MainActor private static var started = 0, answered = 0

    /// Numbered when it starts; its answer counts only if no later one has, and the same account is still in with the
    /// server switched on (checked and written in one step on the main actor, no await between).
    @MainActor static func sync(to base: URL) async {
        started += 1
        let order = started, prefs = current()
        let confirmed: Prefs.Account??
        do {
            try await upload(prefs, to: base)
            confirmed = .some(prefs.account)
        } catch KretaError.http(409) {
            confirmed = .some(nil)  // it polls another account: this phone sends its own notifications again
        } catch {
            log.error("server prefs: \(String(describing: error), privacy: .public)")
            confirmed = nil  // no answer: the last word stands
        }
        guard let confirmed, order > answered else { return }
        answered = order
        guard UserDefaults.standard.bool(forKey: Pref.serverPush), prefs.account == currentAccount else {
            confirmedAccount = nil  // logged out, another account or switched off meanwhile: nothing confirmed now
            return
        }
        confirmedAccount = confirmed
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
        /// The KRÉTA account it polls.
        var account: Prefs.Account?

        enum CodingKeys: CodingKey { case lastPoll, result, loggedIn, account }
        init(from d: Decoder) throws {
            let c = try d.container(keyedBy: CodingKeys.self)
            lastPoll = try c.decodeIfPresent(String.self, forKey: .lastPoll).flatMap(Kreta.parseDate)
            result = try c.decodeIfPresent(String.self, forKey: .result)
            loggedIn = try c.decode(Bool.self, forKey: .loggedIn)
            account = try? c.decodeIfPresent(Prefs.Account.self, forKey: .account)
        }

        /// It polls another account than the phone's: told in Settings.
        func note(current: Prefs.Account?) -> String? {
            guard loggedIn, let account, account != current else { return nil }
            return "A szerver egy másik KRÉTA-fiókot figyel, ezért ezen a telefonon a Firka küldi az értesítéseket. Jelentkeztesd be a szervert ugyanabba a fiókba."
        }
    }

    static func status(from base: URL) async throws -> Status {
        try JSONDecoder().decode(Status.self, from: try await send(URLRequest(url: base.appendingPathComponent("api/status"), timeoutInterval: 15)))
    }
}
