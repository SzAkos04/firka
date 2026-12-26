import Foundation
import Testing
@testable import Firka

/// Tests that share global state (the network stub, the keychain, the cache file, UserDefaults) run one at a time.
@Suite(.serialized) enum Global {}

/// A fake KRÉTA (and push.test, a fake of server/push): every request to *.e-kreta.hu goes to `Stub.route` instead of the internet.
/// URLSession.shared picks up registered protocol classes, so the app's code runs unchanged.
final class Stub: URLProtocol {
    /// `until`: hold the answer back (off the stub's thread, so other requests go on) until it says true, at most 3 s.
    /// `location`: with a 3xx status, a redirect there (URLSession follows it).
    struct Reply {
        var status = 200; var body = "[]"; var until: (@Sendable () -> Bool)? = nil; var location: String? = nil
        var headers: [String: String] = [:]
    }

    nonisolated(unsafe) static var route: (URLRequest) -> Reply = { _ in Reply(status: 404, body: "") }
    nonisolated(unsafe) private static var log: [URLRequest] = []
    private static let lock = NSLock()

    static var requests: [URLRequest] { lock.withLock { log } }
    static func paths() -> [String] { requests.compactMap { $0.url?.path } }

    /// Starts a test: fresh log, the given routes, and the stub switched on.
    static func start(_ route: @escaping (URLRequest) -> Reply) {
        lock.withLock { log = [] }
        Stub.route = route
        URLProtocol.registerClass(Stub.self)
    }

    static func stop() {
        URLProtocol.unregisterClass(Stub.self)
        route = { _ in Reply(status: 404, body: "") }
    }

    override class func canInit(with r: URLRequest) -> Bool {
        let host = r.url?.host ?? ""
        return host.hasSuffix("e-kreta.hu") || host == "push.test" || host.hasSuffix(".neptun.test")
    }
    override class func canonicalRequest(for r: URLRequest) -> URLRequest { r }
    override func stopLoading() {}

    override func startLoading() {
        var r = request
        if r.httpBody == nil, let stream = r.httpBodyStream { r.httpBody = Data(reading: stream) }
        let reply = Stub.lock.withLock { Stub.log.append(r); return Stub.route }(r)
        if let location = reply.location, let to = URL(string: location, relativeTo: r.url) {
            let resp = HTTPURLResponse(url: r.url!, statusCode: reply.status, httpVersion: nil, headerFields: ["Location": to.absoluteString])!
            client?.urlProtocol(self, wasRedirectedTo: URLRequest(url: to.absoluteURL), redirectResponse: resp)
            // not followed: the redirect is the answer
            client?.urlProtocol(self, didReceive: resp, cacheStoragePolicy: .notAllowed)
            client?.urlProtocolDidFinishLoading(self)
            return
        }
        nonisolated(unsafe) let answer = { [self] in
            client?.urlProtocol(self, didReceive: HTTPURLResponse(url: r.url!, statusCode: reply.status, httpVersion: nil, headerFields: reply.headers)!,
                                cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data(reply.body.utf8))
            client?.urlProtocolDidFinishLoading(self)
        }
        guard let until = reply.until else { return answer() }
        DispatchQueue.global().async {
            for _ in 0..<300 where !until() { Thread.sleep(forTimeInterval: 0.01) }
            answer()
        }
    }
}

private extension Data {
    init(reading s: InputStream) {
        self.init()
        s.open()
        defer { s.close() }
        var buf = [UInt8](repeating: 0, count: 4096)
        while s.hasBytesAvailable {
            let n = s.read(&buf, maxLength: buf.count)
            if n <= 0 { break }
            append(buf, count: n)
        }
    }
}

extension URLRequest {
    var query: [String: [String]] {
        let items = URLComponents(url: url!, resolvingAgainstBaseURL: false)?.queryItems ?? []
        return Dictionary(grouping: items, by: \.name).mapValues { $0.compactMap(\.value) }
    }
    var form: [String: String] {
        let pairs = String(decoding: httpBody ?? Data(), as: UTF8.self).split(separator: "&").map { $0.split(separator: "=", maxSplits: 1) }
        return Dictionary(pairs.map { (String($0[0]), String($0.count > 1 ? $0[1] : "").removingPercentEncoding ?? "") }) { $1 }
    }
}

// MARK: - Accounts and responses

/// An unsigned JWT with KRÉTA's claims (the app only reads the payload).
func jwt(institute: String = "klik000000001", user: String = "diak") -> String {
    let payload = Data(#"{"kreta:institute_code":"\#(institute)","kreta:user_name":"\#(user)"}"#.utf8).base64URL
    return "eyJhbGciOiJub25lIn0.\(payload).sig"
}

func testToken(access: String = "acc1", refresh: String = "ref1", expiresIn: TimeInterval = 3600,
               institute: String = "klik000000001", user: String = "diak") -> Token {
    Token(iss: institute, username: user, accessToken: access, refreshToken: refresh,
          idToken: jwt(institute: institute, user: user), expiry: Date().addingTimeInterval(expiresIn))
}

let testUniversity = Institution(name: "Teszt", web: URL(string: "https://uni.neptun.test/hallgatoi/")!,
                                 api: URL(string: "https://uni.neptun.test/hallgatoi/api/")!)

func neptunSession(_ who: String = "a", cookies: [String: String] = [:], expiresIn: TimeInterval = 600, loginID: UUID? = nil) -> NeptunSession {
    NeptunSession(loginID: loginID, institution: testUniversity, accessToken: neptunJWT(who, expires: Date().addingTimeInterval(expiresIn)),
                  cookies: cookies)
}

func grantJSON(access: String, refresh: String? = "ref2", idToken: String? = nil, expiresIn: Int = 1800) -> String {
    let parts = [#""access_token":"\#(access)""#, #""expires_in":\#(expiresIn)"#, #""token_type":"Bearer""#]
        + (refresh.map { [#""refresh_token":"\#($0)""#] } ?? []) + (idToken.map { [#""id_token":"\#($0)""#] } ?? [])
    return "{" + parts.joined(separator: ",") + "}"
}

let studentJSON = #"{"Nev":"Nagy László","IntezmenyNev":"Teszt Gimnázium","Cimek":[],"Gondviselok":[]}"#

/// A timetable entry as KRÉTA sends it (UTC times).
func lessonJSON(_ uid: String, start: Date, cancelled: Bool = false) -> String {
    let f = ISO8601DateFormatter()
    return #"{"Uid":"\#(uid)","Datum":"\#(f.string(from: start.startOfDay))","KezdetIdopont":"\#(f.string(from: start))","VegIdopont":"\#(f.string(from: start.addingTimeInterval(2700)))","Nev":"matematika","Oraszam":1,"Tantargy":\#(subjectJSON),"Tipus":{"Nev":"TanitasiOra"},"Allapot":{"Nev":"\#(cancelled ? "Elmaradt" : "Naplozott")"}}"#
}

func inboxJSON(_ id: Int, kind: String = "BEERKEZETT", deleted: Bool = false, subject: String = "Tárgy", text: String = "Rövid",
               read: Bool = true) -> String {
    #"{"azonosito":\#(id),"isElolvasva":\#(read),"isToroltElem":\#(deleted),"tipus":{"kod":"\#(kind)"},"uzenet":{"azonosito":\#(id),"kuldesDatum":"2026-11-18T09:50:50","feladoNev":"Varga Szabolcs","targy":"\#(subject)","szoveg":"\#(text)"}}"#
}

/// A reply held back (Stub.Reply.until) until the test lets it go: a race made to happen, not hoped for.
final class Gate: @unchecked Sendable {
    private let lock = NSLock()
    private var open = false
    func release() { lock.withLock { open = true } }
    var isOpen: Bool { lock.withLock { open } }
    /// Until released (at most 3 s).
    func wait() async { for _ in 0..<600 where !isOpen { try? await Task.sleep(for: .milliseconds(5)) } }
}

/// A count shared with a stub's reply closure: 0, 1, 2… one per call.
final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var n = 0
    func next() -> Int { lock.withLock { defer { n += 1 }; return n } }
}

extension Stub {
    /// Until a request has reached the stub (at most 3 s).
    static func waitForRequest(where match: @Sendable (URLRequest) -> Bool = { _ in true }) async throws {
        for _ in 0..<300 where !requests.contains(where: match) { try await Task.sleep(for: .milliseconds(10)) }
    }
}

/// A value shared with a stub's reply closure.
final class Box<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var v: T
    init(_ v: T) { self.v = v }
    var value: T { get { lock.withLock { v } } set { lock.withLock { v = newValue } } }
}

/// The app's own saved state (settings, logins, the cache file) put aside for one test, which starts logged out with
/// nothing saved and no real Live Activity. A suite holds one: Swift Testing makes a new suite for every test, so all of
/// it is put back as the test ends, whatever failed in it.
final class SavedAppState {
    private let keys = [Pref.demo, Pref.surpriseGrades, Pref.liveActivity, Pref.lastBackgroundRun, Pref.account, Pref.installed, Pref.settingsOwner]
        + Accounts.keys
    private let prefs: [String: Any]
    private let token = Token.load(), neptun = NeptunSession.load(), parked = Accounts.all() ?? []
    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent("accounts-\(UUID())")
    private let cache = try? Data(contentsOf: Snapshot.file)

    init() {
        prefs = Dictionary(uniqueKeysWithValues: keys.compactMap { k in UserDefaults.standard.object(forKey: k).map { (k, $0) } })
        try? FileManager.default.moveItem(at: Accounts.folder, to: folder)
        clear()
        UserDefaults.standard.set(true, forKey: Pref.installed)  // no reinstall clean-up when a store opens
        UserDefaults.standard.set(false, forKey: Pref.liveActivity)
    }

    deinit {
        Stub.stop()
        (TestFault.keychainWrites, TestFault.keychainDeletes, TestFault.cacheWrites) = (false, false, false)  // or nothing below works
        (TestFault.failingDeletes, TestFault.failingWrites, TestFault.moves) = ([], [], false)
        (TestFault.keychainLocked, TestFault.steps) = (false, nil)
        clear()
        for (k, v) in prefs { UserDefaults.standard.set(v, forKey: k) }
        token?.save()
        neptun?.save()
        if !parked.isEmpty { _ = Keychain.save(parked, account: Accounts.key) }
        try? FileManager.default.moveItem(at: folder, to: Accounts.folder)
        try? cache?.write(to: Snapshot.file)
        Accounts.reload()  // the settings held in memory too
    }

    private func clear() {
        keys.forEach { UserDefaults.standard.removeObject(forKey: $0) }
        Token.delete()
        NeptunSession.delete()
        Keychain.delete(account: Accounts.key)
        try? FileManager.default.removeItem(at: Accounts.folder)
        Snapshot.delete()
    }
}

/// Until `done` (the main actor gets its turns meanwhile), at most `seconds`: a step that never comes fails its test, it doesn't hang it.
@MainActor func until(_ seconds: Double = 1, _ done: () -> Bool) async {
    for _ in 0..<Int(seconds * 200) where !done() { try? await Task.sleep(for: .milliseconds(5)) }
}
