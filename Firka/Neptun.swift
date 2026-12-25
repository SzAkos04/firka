import Foundation

// Neptun (universities), NEPTUN_PLAN.md. Follows BME's own web client: Bearer token plus cookies, renewal through
// Account/GetNewTokens 30 s before expiry, answers wrapped in `data`. Response bodies come from open-source
// references, NOT verified at BME: check every UNVERIFIED type with scripts/neptun-check.mjs before a release.

/// A logged-in Neptun session, kept in the Keychain. No password: the user logs in on Neptun's own page.
struct NeptunSession: Codable, Equatable {
    var loginID: UUID?
    var institution: Institution
    var accessToken: String
    /// The cookies of the Neptun host by name (the refresh token travels in one of them).
    var cookies: [String: String]

    /// From the token's own `exp` claim (it's a JWT); a token we can't read counts as expired.
    var expiry: Date {
        (Kreta.jwtPayload(accessToken)["exp"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) } ?? .distantPast
    }

    var cookieHeader: String { cookies.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: "; ") }

    static let account = "neptun"

    static func load() -> NeptunSession? { Keychain.load(NeptunSession.self, account: account) }
    /// In place, like Token.save. false: the Keychain didn't take it.
    @discardableResult func save() -> Bool { Keychain.save(self, account: Self.account) }
    @discardableResult static func delete() -> Bool { Keychain.delete(account: account) }
    static var isLocked: Bool { Keychain.isLocked(account: account) }
}

/// Neptun's API with one session: renews it before it runs out (one renewal at a time) and after a 401.
actor NeptunClient {
    /// Where the logged-in session lives (the Keychain in the app): shared by the app's and the background task's clients.
    struct Store: Sendable {
        /// The session as kept now, by the one a client holds; nil: gone (logged out, or signed in anew).
        var find: @Sendable (NeptunSession) -> NeptunSession?
        /// On the main actor.
        var save: @Sendable (NeptunSession) -> Bool
        /// With its own account, active or parked.
        static let keychain = Store(find: { if case .neptun(let s)? = Accounts.stored(.neptun($0)) { s } else { nil } },
                                    save: { Accounts.keep(.neptun($0)) })
    }

    private(set) var session: NeptunSession
    private let store: Store?

    init(session: NeptunSession, store: Store? = nil) {
        self.session = session
        self.store = store
    }

    /// GET `path` under the API address; the answer's `data`.
    func get<T: Decodable>(_ path: String, query: [URLQueryItem] = []) async throws -> T {
        var comps = URLComponents(url: session.institution.api.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
        if !query.isEmpty { comps.queryItems = query }
        let data = try await send(URLRequest(url: comps.url!, timeoutInterval: 30))
        do {
            return try Kreta.apiDecoder.decode(NeptunWrapped<T>.self, from: data).data
        } catch {
            log.error("\(path, privacy: .public): unexpected answer (\(String(describing: type(of: error)), privacy: .public), \(data.count, privacy: .public) bytes)")
            throw error
        }
    }

    private func send(_ base: URLRequest) async throws -> Data {
        var sent: NeptunSession?  // the session the last try went with: a 401 is about that one, not a newer one
        for attempt in 0..<2 {
            if let sent { try await renew(after: sent) } else if session.expiry.addingTimeInterval(-30) < Date() { try await renew(after: nil) }
            sent = session
            var r = base
            r.httpShouldHandleCookies = false  // the session's own cookies, not the shared jar's
            r.setValue("Bearer \(session.accessToken)", forHTTPHeaderField: "authorization")
            r.setValue(session.cookieHeader, forHTTPHeaderField: "cookie")
            r.setValue("application/json", forHTTPHeaderField: "accept")
            let (data, resp) = try await URLSession.shared.data(for: r)
            let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if sent?.accessToken == session.accessToken { try await keepCookies(resp) }  // a late answer's cookies are older than the session's
            if status == 401 { if attempt == 0 { continue }; throw KretaError.reauth }
            guard (200..<300).contains(status) else { throw KretaError.http(status) }
            return data
        }
        throw KretaError.reauth
    }

    /// `turnedAway`: the session a 401 came back for; renewed meanwhile by another request: nothing to do.
    private func renew(after turnedAway: NeptunSession?) async throws {
        if let turnedAway, turnedAway.accessToken != session.accessToken { return }
        session = try await NeptunRenewals.shared.renew(session, store: store)
    }

    static func newTokens(_ s: NeptunSession) async throws -> NeptunSession {
        var r = URLRequest(url: s.institution.api.appendingPathComponent("Account/GetNewTokens"), timeoutInterval: 20)
        r.httpMethod = "POST"
        r.httpBody = Data("{}".utf8)
        r.httpShouldHandleCookies = false
        r.setValue("application/json", forHTTPHeaderField: "content-type")
        r.setValue("Bearer \(s.accessToken)", forHTTPHeaderField: "authorization")
        r.setValue(s.cookieHeader, forHTTPHeaderField: "cookie")
        let (data, resp) = try await URLSession.shared.data(for: r)
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if [400, 401, 403].contains(status) { throw KretaError.reauth }  // refused: the session is over
        guard status == 200 else { throw KretaError.http(status) }  // busy or down: the session may still be good
        // at PTE the token is at the top level, BME's client may wrap it in `data` (UNVERIFIED): take either
        struct Tokens: Decodable { var accessToken: String?; var data: Inner?; struct Inner: Decodable { var accessToken: String? } }
        guard let t = try? JSONDecoder().decode(Tokens.self, from: data), let access = t.accessToken ?? t.data?.accessToken,
              !access.isEmpty else {
            throw KretaError.badAnswer  // not a refusal: keep the session for the next try
        }
        var new = s
        new.accessToken = access
        new.cookies.merge(cookies(resp, institution: s.institution)) { $1 }
        return new
    }

    private func keepCookies(_ resp: URLResponse) async throws {
        let fresh = Self.cookies(resp, institution: session.institution)
        guard !fresh.isEmpty else { return }
        let sent = session
        session.cookies.merge(fresh) { $1 }
        if let store {
            try await MainActor.run {
                guard var current = store.find(sent), current.accessToken == sent.accessToken else { return }
                current.cookies.merge(fresh) { $1 }
                guard store.save(current) else { throw KretaError.storage }
            }
        }
    }

    private static func cookies(_ resp: URLResponse, institution: Institution) -> [String: String] {
        guard let h = resp as? HTTPURLResponse, let fields = h.allHeaderFields as? [String: String] else { return [:] }
        return Dictionary(HTTPCookie.cookies(withResponseHeaderFields: fields, for: institution.api).map { ($0.name, $0.value) }) { $1 }
    }
}

extension NeptunClient.Store {
    /// One session's own store.
    init(load: @escaping @Sendable () -> NeptunSession?, save: @escaping @Sendable (NeptunSession) -> Bool) {
        self.init(find: { s in load().flatMap { $0.loginID == s.loginID ? $0 : nil } }, save: save)
    }
}

/// One renewal per session at a time, whichever client asks (the app's and the background task's have their own).
actor NeptunRenewals {
    static let shared = NeptunRenewals()
    private struct Key: Hashable { let institution: Institution; let token: String; let persisted: Bool }
    private var running: [Key: Task<NeptunSession, Error>] = [:]

    func renew(_ asked: NeptunSession, store: NeptunClient.Store?) async throws -> NeptunSession {
        var s = asked
        if let store {
            guard let stored = store.find(s), stored.institution == s.institution else { throw KretaError.reauth }
            if stored.accessToken != s.accessToken { return stored }
            s = stored  // the same token, perhaps with newer (rotated) cookies: those carry the refresh token
        }
        let key = Key(institution: s.institution, token: s.accessToken, persisted: store != nil)
        if let t = running[key] { return try await t.value }
        let task = Task { @MainActor in
            try await Renewal.hold {
                var result = try await NeptunClient.newTokens(s)
                if let store {
                    guard let current = store.find(s), current.institution == s.institution,
                          current.accessToken == s.accessToken else { throw KretaError.reauth }
                    result.loginID = current.loginID
                    guard store.save(result) else { throw KretaError.storage }
                }
                return result
            }
        }
        running[key] = task
        defer { running[key] = nil }
        return try await task.value
    }
}

/// Every answer is `{ "data": … }` (BME's client unwraps it the same way).
struct NeptunWrapped<T: Decodable>: Decodable { var data: T }

enum NeptunError: Error, Equatable {
    case notNeptun
}

/// Taking the session over from Neptun's own page after the user logged in there (NeptunLoginPage).
enum NeptunLogin {
    /// Only the token's key (BME's client keeps it in sessionStorage), not the page's whole storage.
    static let script = "JSON.stringify({access_token: sessionStorage.getItem('access_token') || localStorage.getItem('access_token') || ''})"

    /// The university's own page over HTTPS: an SSO page on the way (its own storage) is never read.
    static func canRead(_ url: URL?, institution: Institution) -> Bool {
        guard let url, let host = url.host else { return false }
        return url.scheme == "https" && host == institution.web.host && (url.port ?? 443) == (institution.web.port ?? 443)
    }

    /// `storage`: the page's sessionStorage (BME's client keeps `access_token` there); `cookies`: the web view's.
    /// Only the university's own cookies are kept.
    static func session(storage: [String: String], cookies: [HTTPCookie], institution: Institution) -> NeptunSession? {
        guard let token = storage["access_token"], !token.isEmpty, let host = institution.api.host else { return nil }
        let domain = { (c: HTTPCookie) in c.domain.hasPrefix(".") ? String(c.domain.dropFirst()) : c.domain }
        let path = institution.api.path.hasSuffix("/") ? institution.api.path : institution.api.path + "/"  // URL.path drops it
        // RFC 6265 path-match: the cookie's path is the API path or a directory above it
        let onPath = { (c: HTTPCookie) in
            path == c.path || (path.hasPrefix(c.path) && (c.path.hasSuffix("/") || path.dropFirst(c.path.count).hasPrefix("/")))
        }
        let own = cookies.filter { c in
            (host == domain(c) || host.hasSuffix("." + domain(c))) && onPath(c) && (c.expiresDate ?? .distantFuture) > Date()  // expired = deleted
        }
        // one value per name: the most specific (own host over parent domain, longer path), as a browser would send first
        let byName = Dictionary(grouping: own, by: \.name).compactMapValues { same in
            same.max { (domain($0).count, $0.path.count) < (domain($1).count, $1.path.count) }?.value
        }
        return NeptunSession(institution: institution, accessToken: token, cookies: byName)
    }
}
