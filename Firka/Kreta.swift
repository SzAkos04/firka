import Foundation
import CryptoKit
import os
import UIKit

let log = Logger(subsystem: "firka", category: "app")

/// What a log line says about an error: its kind, code or HTTP status, and for a decoding error the field path.
/// Never its full description, which can carry the school's URL, dates or response text.
func logSummary(_ error: Error) -> String {
    switch error {
    case let e as KretaError: return "KretaError.\(e)"
    case let e as NeptunError: return "NeptunError.\(e)"
    case let e as URLError: return "URLError \(e.code.rawValue)"
    case let e as DecodingError:
        let (kind, context): (String, DecodingError.Context?) = switch e {
        case .typeMismatch(_, let c): ("typeMismatch", c)
        case .valueNotFound(_, let c): ("valueNotFound", c)
        case .keyNotFound(let k, let c): ("keyNotFound \(k.stringValue)", c)
        case .dataCorrupted(let c): ("dataCorrupted", c)
        @unknown default: ("unknown", nil)
        }
        let path = context?.codingPath.map { $0.intValue.map(String.init) ?? $0.stringValue }.joined(separator: ".") ?? ""
        return "DecodingError.\(kind)" + (path.isEmpty ? "" : " at \(path)")
    case is CancellationError: return "cancelled"
    default:
        let ns = error as NSError
        return "\(type(of: error)) \(ns.domain) \(ns.code)"
    }
}

// MARK: - Token

struct Token: Codable {
    var loginID: UUID?
    var iss: String          // institute code, e.g. "klik012345001"
    var username: String
    var accessToken: String
    var refreshToken: String
    var idToken: String
    var expiry: Date

    static let account = "kreta-token"

    static func load() -> Token? { Keychain.load(Token.self, account: account) }
    /// false: not kept (see Keychain.save); callers keep the previous session.
    @discardableResult func save() -> Bool { Keychain.save(self, account: Token.account) }
    /// false: still in the Keychain (locked, say); gone or never there is true.
    @discardableResult static func delete() -> Bool { Keychain.delete(account: account) }
    static var isLocked: Bool { Keychain.isLocked(account: account) }
}

// MARK: - Auth (OAuth2 + PKCE against idp.e-kreta.hu, same as the official app)

struct PKCE {
    let verifier: String
    let challenge: String
    let state: String

    init() {
        verifier = PKCE.random(32)
        challenge = Data(SHA256.hash(data: Data(verifier.utf8))).base64URL
        state = PKCE.random(16)
    }

    private static func random(_ n: Int) -> String {
        Data((0..<n).map { _ in UInt8.random(in: .min ... .max) }).base64URL  // the system's secure generator, which can't fail
    }

    var loginURL: URL {
        let s = "\(Kreta.idp)/Account/Login?ReturnUrl=%2Fconnect%2Fauthorize%2Fcallback%3Fredirect_uri%3Dhttps%253A%252F%252Fmobil.e-kreta.hu%252Fellenorzo-student%252Fprod%252Foauthredirect%26client_id%3D\(Kreta.clientId)%26response_type%3Dcode%26prompt%3Dlogin%26state%3D\(state)%26nonce%3D\(state)%26scope%3Dopenid%2520email%2520offline_access%2520kreta-ellenorzo-webapi.public%2520kreta-eugyintezes-webapi.public%2520kreta-fileservice-webapi.public%2520kreta-mobile-global-webapi.public%2520kreta-dkt-webapi.public%2520kreta-ier-webapi.public%26code_challenge%3D\(challenge)%26code_challenge_method%3DS256%26suppressed_prompt%3Dlogin"
        return URL(string: s)!
    }
}

extension Data {
    var base64URL: String {
        base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }
}

/// A request stopped because the screen that asked for it went away (paging, switching tabs): not an error.
func isCancellation(_ error: Error) -> Bool {
    error is CancellationError || (error as? URLError)?.code == .cancelled
}

enum KretaError: LocalizedError, Equatable {
    case reauth
    case http(Int)
    /// An answer of a shape we don't know.
    case badAnswer
    case storage

    var errorDescription: String? {
        switch self {
        case .reauth: "Lejárt a bejelentkezés, jelentkezz be újra."
        case .http(let code): "A szerver hibát jelzett (\(code)). Próbáld újra később."
        case .storage: AppStore.notSaved
        case .badAnswer: "A szerver válasza nem értelmezhető. Próbáld újra később."
        }
    }
}

struct LoginRefused: LocalizedError {
    var errorDescription: String? { "A bejelentkezés nem sikerült vagy megszakadt. Próbáld újra." }
}

enum Kreta {
    static let idp = "https://idp.e-kreta.hu"
    /// Teacher messages and their attachments.
    static let messaging = "https://eugyintezes.e-kreta.hu/api/v1"
    static let clientId = "kreta-ellenorzo-student-mobile-ios"
    static let redirectPath = "/ellenorzo-student/prod/oauthredirect"
    static let userAgent = "eKretaStudent/264745 CFNetwork/1494.0.7 Darwin/23.4.0"
    static let apiKey = "21ff6c25-d1da-4a68-a811-c881a6057463"

    // Formatters are expensive to create; these are thread-safe for parsing.
    nonisolated(unsafe) private static let iso = ISO8601DateFormatter()
    nonisolated(unsafe) private static let isoFraction: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    private static let localFormats: [DateFormatter] = ["yyyy-MM-dd'T'HH:mm:ss.SSS", "yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd"]
        .map(DateFormatter.school)  // no zone: the school's time

    /// KRÉTA sends ISO-8601 with or without fractional seconds / timezone.
    static func parseDate(_ s: String) -> Date? { quickDate(s) ?? formattedDate(s) }

    private static let quickUTC = Date.ISO8601FormatStyle().year().month().day().time(includingFractionalSeconds: false)
    private static let quickDay = Date.ISO8601FormatStyle(timeZone: .school).year().month().day()
    private static let quickLocal = Date.ISO8601FormatStyle(timeZone: .school).year().month().day().time(includingFractionalSeconds: false)

    /// What KRÉTA's rows are full of ("2026-12-01T07:00:00Z", with a fraction, without a zone, or a day alone), to the same instant as
    /// the formatters, which take a hundred times as long for each of a sync's many hundred dates. nil: left to them.
    static func quickDate(_ s: String) -> Date? {
        if s.utf8.count == 10 {  // until 1983 the clocks changed at midnight
            return (try? quickDay.parse(s)).flatMap { quickDay.format($0) == s && $0.timeIntervalSince1970 > 473_385_600 ? $0 : nil }
        }
        let time = String(s.prefix(19)), rest = s.dropFirst(19), zone = rest.last == "Z", style = zone ? quickUTC : quickLocal
        // written back the same: no 25:00, no 30 February, nothing out of its place
        guard let d = try? style.parse(time), style.format(d) == time else { return nil }
        // the hour that comes twice in October: the formatters' choice
        if !zone, style.format(d.addingTimeInterval(3600)) == time { return nil }
        if rest.isEmpty || rest == "Z" { return d }
        let digits = rest.dropFirst().dropLast(zone ? 1 : 0)
        guard rest.first == ".", !digits.isEmpty, digits.utf8.allSatisfy({ (48...57).contains($0) }),
              let ms = Double((digits + "00").prefix(3)) else { return nil }
        return Date(timeIntervalSince1970: d.timeIntervalSince1970 + ms / 1000)  // to the millisecond, cut, as they do
    }

    /// Every other form, by the formatters.
    static func formattedDate(_ s: String) -> Date? {
        if let d = iso.date(from: s) ?? isoFraction.date(from: s) { return d }
        for f in localFormats { if let d = f.date(from: s) { return d } }
        return nil
    }

    static let apiDecoder: JSONDecoder = {
        let d = JSONDecoder()
        d.keyDecodingStrategy = .custom { keys in
            let k = keys.last!.stringValue
            return AnyKey(k.prefix(1).lowercased() + k.dropFirst())
        }
        d.dateDecodingStrategy = .custom { dec in
            let s = try dec.singleValueContainer().decode(String.self)
            guard let date = parseDate(s) else {
                throw DecodingError.dataCorrupted(.init(codingPath: dec.codingPath, debugDescription: "Bad date \(s)"))
            }
            return date
        }
        return d
    }()

    private struct AnyKey: CodingKey {
        var stringValue: String
        var intValue: Int? { nil }
        init(_ s: String) { stringValue = s }
        init?(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { nil }
    }

    // MARK: token endpoint

    static func exchange(code: String, verifier: String) async throws -> Token {
        try await tokenRequest([
            "code": code, "code_verifier": verifier,
            "redirect_uri": "https://mobil.e-kreta.hu" + redirectPath,
            "client_id": clientId, "grant_type": "authorization_code",
        ], old: nil)
    }

    static func refresh(_ t: Token) async throws -> Token {
        try await tokenRequest([
            "institute_code": t.iss, "refresh_token": t.refreshToken,
            "grant_type": "refresh_token", "client_id": clientId,
        ], old: t)
    }

    private static func tokenRequest(_ form: [String: String], old: Token?) async throws -> Token {
        var req = URLRequest(url: URL(string: "\(idp)/connect/token")!, timeoutInterval: 20)  // a background refresh has ~30 s
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded; charset=UTF-8", forHTTPHeaderField: "content-type")
        req.setValue(userAgent, forHTTPHeaderField: "user-agent")
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        req.httpBody = form.map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: allowed)!)" }
            .joined(separator: "&").data(using: .utf8)

        let (data, resp) = try await URLSession.shared.data(for: req)
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if status == 400 || status == 401 { throw KretaError.reauth }  // invalid/expired grant
        guard status == 200 else { throw KretaError.http(status) }

        struct Grant: Decodable {
            var id_token: String?
            var access_token: String
            var refresh_token: String?
            var expires_in: Double
        }
        let g = try JSONDecoder().decode(Grant.self, from: data)
        guard !g.access_token.isEmpty else { throw KretaError.badAnswer }  // not a new login: keep the old token
        let idToken = g.id_token ?? old?.idToken ?? ""
        let claims = jwtPayload(idToken)
        let token = Token(
            loginID: old?.loginID, iss: claims["kreta:institute_code"] as? String ?? old?.iss ?? "",
            username: claims["kreta:user_name"] as? String ?? old?.username ?? "",
            accessToken: g.access_token,
            refreshToken: g.refresh_token ?? old?.refreshToken ?? "",
            idToken: idToken,
            expiry: Date().addingTimeInterval(g.expires_in - 60))
        // without the school, the user or a way to renew it the login is unusable: keep the saved one
        guard !token.iss.isEmpty, !token.username.isEmpty, !token.refreshToken.isEmpty else { throw KretaError.badAnswer }
        return token
    }

    static func jwtPayload(_ jwt: String) -> [String: Any] {
        let parts = jwt.split(separator: ".")
        guard parts.count > 1 else { return [:] }
        var b64 = parts[1].replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        b64 += String(repeating: "=", count: (4 - b64.count % 4) % 4)
        guard let data = Data(base64Encoded: b64),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [:] }
        return obj
    }
}

extension Kreta {
    /// KRÉTA's login ends on the redirect page; the web view stops there. What it ends with: nil when `url` isn't that
    /// page; else its code, or a failure (refused, e.g. `error=access_denied`, no code, or another login's state: OAuth's
    /// CSRF check) so the login screen isn't left waiting.
    static func redirectOutcome(_ url: URL, state: String) -> Result<String, Error>? {
        guard url.path == redirectPath else { return nil }
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func values(_ name: String) -> [String] { items.filter { $0.name == name }.map { $0.value ?? "" } }
        // exactly one state (ours), one non-blank code, and no error: anything else is refused, not guessed at
        guard values("error").isEmpty, values("state") == [state], values("code").count == 1, let code = values("code").first,
              !code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return .failure(LoginRefused()) }
        return .success(code)
    }
}

// MARK: - API client

/// Keeps the app running while a login's renewal is out. A refresh token works once: were iOS to suspend the app after the
/// request left, the answer with the new one would be lost and the next renewal refused, a lost login.
@MainActor enum Renewal {
    /// How many are held now (for the tests).
    private(set) static var held = 0

    private final class Slot { var id = UIBackgroundTaskIdentifier.invalid }

    static func hold<T: Sendable>(_ work: @MainActor () async throws -> T) async rethrows -> T {
        let slot = Slot()
        func end() {
            guard slot.id != .invalid else { return }
            UIApplication.shared.endBackgroundTask(slot.id)
            slot.id = .invalid
        }
        held += 1
        // iOS's time ran out first: ended here too, or iOS kills the app
        slot.id = UIApplication.shared.beginBackgroundTask(withName: "firka.renewal") { MainActor.assumeIsolated { end() } }
        defer { held -= 1; end() }
        return try await work()
    }
}

/// One token renewal at a time for the whole app, foreground and background task alike.
/// KRÉTA's refresh tokens are single-use: two parallel renewals with the same one would log the user out.
actor TokenRefresher {
    static let shared = TokenRefresher()
    /// By account (institute and user): two accounts' renewals are never shared. Not by the login's id: one from before ids
    /// gets one when it's parked, and its token is still redeemed once.
    private struct Key: Hashable { let institution: String; let user: String; let refresh: String }
    private var running: [Key: Task<Token, Error>] = [:]

    func fresh(_ token: Token, force: Bool) async throws -> Token {
        // The keychain is the source of truth: another client (e.g. the background task) may have renewed it already. Its
        // account may be parked by now.
        let current = Self.stored(token) ?? token
        // by the refresh token about to be redeemed, so clients holding older generations share one renewal
        let key = Key(institution: token.iss, user: token.username, refresh: current.refreshToken)
        if let running = running[key] { return try await running.value }
        if current.accessToken != token.accessToken, current.expiry > Date() { return current }
        if !force, current.expiry > Date() { return current }
        let task = Task { @MainActor in
            try await Renewal.hold {
                var renewed = try await Kreta.refresh(current)
                // where the login is now, active or parked meanwhile; logged out or signed in anew: this one is over
                guard let stored = Self.stored(current), stored.refreshToken == current.refreshToken else { throw KretaError.reauth }
                renewed.loginID = stored.loginID
                guard Accounts.keep(.kreta(renewed)) else { throw KretaError.storage }
                return renewed
            }
        }
        running[key] = task
        defer { running[key] = nil }
        return try await task.value
    }

    private static func stored(_ token: Token) -> Token? {
        if case .kreta(let t)? = Accounts.stored(.kreta(token)) { t } else { nil }
    }
}

/// A sent message isn't led on: whatever another page says, a 401 too, is no answer to the message. The redirect itself is
/// what the caller gets.
private final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest) async -> URLRequest? { nil }
}

/// Decodes one element, or nil if it's malformed, so one odd item doesn't wipe a whole list.
struct Lossy<T: Decodable>: Decodable {
    let value: T?
    init(from decoder: Decoder) throws { value = try? T(from: decoder) }

    static func values(in rows: [Self]) throws -> [T] {
        let valid = rows.compactMap(\.value)
        guard rows.isEmpty || !valid.isEmpty else { throw KretaError.badAnswer }
        return valid
    }
}

actor KretaClient {
    private(set) var token: Token

    init(token: Token) { self.token = token }

    /// - turnedAway: the token a 401 came back for. Renewed meanwhile (another request of ours did it): use that.
    private func freshToken(turnedAway: Token? = nil) async throws -> Token {
        if let turnedAway, token.accessToken != turnedAway.accessToken { return token }
        let force = turnedAway != nil
        if !force && token.expiry > Date() { return token }
        token = try await TokenRefresher.shared.fresh(token, force: force)
        return token
    }

    /// Like `list`, for a full URL (the messaging service lives on another host).
    func list<T: Decodable>(fullURL: String) async throws -> [T] {
        guard let url = URL(string: fullURL) else { return [] }
        let items = try Kreta.apiDecoder.decode([Lossy<T>].self, from: try await raw(url, timeout: 30))
        return try Lossy.values(in: items)
    }

    /// One Monday–Sunday week of the timetable. KRÉTA filters `datumTol` by the UTC date, so an all-day
    /// event at local midnight on Monday (23:00 UTC on Sunday) would fall out of every week: ask from the
    /// day before and keep the week's own (local) days.
    /// All or nothing: a row that can't be read may be one of the week's lessons, so the week isn't known (its cached
    /// lessons and calendar events stay) rather than known without it.
    func week(_ start: Date) async throws -> [Ora] {
        let end = start.adding(days: 7)
        let rows: [Lossy<Ora>] = try await get("OrarendElemek", from: start.adding(days: -1), to: start.adding(days: 6))
        let items = rows.compactMap(\.value)
        // a lesson of the week that ends before it starts is as unreadable (school-calendar events may have no length)
        let broken = items.filter { $0.kezdetIdopont >= start && $0.kezdetIdopont < end && $0.tipus.nev != "TanevRendjeEsemeny"
                                    && $0.kezdetIdopont >= $0.vegIdopont }
        guard items.count == rows.count, broken.isEmpty else {
            log.error("OrarendElemek: \(rows.count - items.count + broken.count, privacy: .public) malformed rows, the week stays unloaded")
            throw KretaError.badAnswer
        }
        return Ora.keep(items, from: start, to: end)
    }

    /// A list endpoint; malformed items are skipped (and logged) instead of failing the request.
    /// - complete: all or nothing: a row that can't be read may be one that counts (a grade, an absence), so the
    ///   list isn't known rather than known without it (its labels are read leniently: `Lenient`).
    func list<T: Decodable>(_ path: String, from: Date? = nil, to: Date? = nil, query: [URLQueryItem] = [], complete: Bool = false) async throws -> [T] {
        let items: [Lossy<T>] = try await get(path, from: from, to: to, query: query)
        let ok = try Lossy.values(in: items)
        if ok.count < items.count {
            log.error("\(path, privacy: .public): \(items.count - ok.count, privacy: .public) malformed items\(complete ? ", the list stays unloaded" : " skipped", privacy: .public)")
            if complete { throw KretaError.badAnswer }
        }
        return ok
    }

    func get<T: Decodable>(_ path: String, from: Date? = nil, to: Date? = nil, query: [URLQueryItem] = []) async throws -> T {
        guard !token.iss.isEmpty, var comps = URLComponents(string: "https://\(token.iss).e-kreta.hu/ellenorzo/v3/sajat/\(path)") else {
            throw KretaError.reauth
        }
        var items = query
        if let from { items.append(.init(name: "datumTol", value: Shared.dayFormat.string(from: from))) }
        if let to { items.append(.init(name: "datumIg", value: Shared.dayFormat.string(from: to))) }
        if !items.isEmpty { comps.queryItems = items }
        guard let url = comps.url else { throw KretaError.reauth }
        let data = try await raw(url)
        do {
            return try Kreta.apiDecoder.decode(T.self, from: data)
        } catch {
            log.error("\(path, privacy: .public): decode failed: \(logSummary(error), privacy: .public)")
            throw error
        }
    }

    /// Any KRÉTA URL with the user's token (also the messaging service and file downloads).
    func raw(_ url: URL, timeout: TimeInterval = 20) async throws -> Data { try await response(url, timeout: timeout).data }

    private static func request(_ url: URL, _ t: Token, timeout: TimeInterval) -> URLRequest {
        var req = URLRequest(url: url, timeoutInterval: timeout)
        req.setValue("*/*", forHTTPHeaderField: "accept")
        req.setValue(Kreta.userAgent, forHTTPHeaderField: "user-agent")
        req.setValue("Bearer \(t.accessToken)", forHTTPHeaderField: "authorization")
        req.setValue(Kreta.apiKey, forHTTPHeaderField: "apiKey")
        return req
    }

    /// `raw` with the answer's MIME type (a file download checks it).
    func response(_ url: URL, timeout: TimeInterval = 20) async throws -> (data: Data, type: String?) {
        var turnedAway: Token?
        for attempt in 0..<2 {
            let t = try await freshToken(turnedAway: turnedAway)
            let (data, resp) = try await URLSession.shared.data(for: Self.request(url, t, timeout: timeout))
            let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if status == 401 {
                if attempt == 0 { turnedAway = t; continue }  // token revoked early: refresh once and retry
                throw KretaError.reauth
            }
            guard (200..<300).contains(status) else {
                log.error("HTTP \(status, privacy: .public) (\(url.path, privacy: .private))")
                throw KretaError.http(status)
            }
            return (data, resp.mimeType)
        }
        throw KretaError.reauth
    }

    /// What fails before anything leaves the phone: the message surely didn't go. Any other failure may have come after.
    private static let notLeft: Set<URLError.Code> = [.notConnectedToInternet, .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed,
                                                      .dataNotAllowed, .internationalRoamingOff]

    /// Sends a message, once: KRÉTA may have it from the moment it leaves, so only a 401, which turned it away unread, is
    /// tried again. `MessageError.maybeSent` when no answer says whether it was taken.
    /// - allowed: asked right before each try; false (another account is logged in by now) and it doesn't leave.
    func post(_ url: URL, json: Data, while allowed: @Sendable () -> Bool) async throws {
        var turnedAway: Token?
        for _ in 0..<2 {
            let t = try await freshToken(turnedAway: turnedAway)
            guard allowed() else { throw CancellationError() }
            var req = Self.request(url, t, timeout: 30)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "content-type")
            req.setValue("hu-HU", forHTTPHeaderField: "X-Uzenet-Lokalizacio")
            req.httpBody = json
            let data: Data, resp: URLResponse
            do {
                (data, resp) = try await URLSession.shared.data(for: req, delegate: NoRedirect())
            } catch let e as URLError where Self.notLeft.contains(e.code) {
                throw e
            } catch {
                log.error("message: no answer: \(logSummary(error), privacy: .public)")
                throw MessageError.maybeSent
            }
            let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if status == 401 { turnedAway = t; continue }
            let answer = try? JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed)
            // KRÉTA's own error code, whatever status it comes with
            switch (answer as? [String: Any])?["hibakod"] {
            case nil, is NSNull, "" as String: break
            case let code as String:
                log.error("message refused: HTTP \(status, privacy: .public)")
                throw code == "UzenetKuldesEngedelyRule" ? MessageError.notAllowed : .refused
            default:
                log.error("message: HTTP \(status, privacy: .public) with an unknown kind of error code")
                throw MessageError.maybeSent
            }
            if (200..<300).contains(status), data.isEmpty || answer != nil { return }
            log.error("message: HTTP \(status, privacy: .public) without a known answer")
            // a page instead of an answer, a redirect, a server that broke down or gave up on it: it may have been taken
            throw (400..<500).contains(status) && status != 408 ? KretaError.http(status) : MessageError.maybeSent
        }
        throw KretaError.reauth
    }
}

/// Tests only: makes writes fail, as a full or locked Keychain or a full disk would.
enum TestFault {
    #if DEBUG
    nonisolated(unsafe) static var keychainWrites = false
    nonisolated(unsafe) static var cacheWrites = false
    nonisolated(unsafe) static var keychainDeletes = false
    /// Only these Keychain accounts ("kreta-token", "neptun", "parked") refuse deletion, or a write.
    nonisolated(unsafe) static var failingDeletes: Set<String> = []
    nonisolated(unsafe) static var failingWrites: Set<String> = []
    /// A parked snapshot can't be moved back into place.
    nonisolated(unsafe) static var moves = false
    /// A change of account goes on for this many steps and stops there, as if the app were killed (Accounts.step).
    nonisolated(unsafe) static var steps: Int?
    /// As before the first unlock after a restart: saved logins exist but can't be read (deleting still works).
    nonisolated(unsafe) static var keychainLocked = false
    #else
    static let keychainWrites = false
    static let cacheWrites = false
    static let keychainDeletes = false
    static let failingDeletes: Set<String> = []
    static let failingWrites: Set<String> = []
    static let moves = false
    static let keychainLocked = false
    #endif
}
