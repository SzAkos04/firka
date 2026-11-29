import Foundation

// Neptun (universities), NEPTUN_PLAN.md. What BME's own web client does is followed exactly (Bearer token plus
// cookies, renewal through Account/GetNewTokens with an empty body 30 s before expiry, answers wrapped in `data`).
// Response *bodies* come from the open-source references and are NOT verified at BME yet: every type below marked
// UNVERIFIED must be checked against a real capture before a release (scripts/neptun-check.mjs, section 5 of the plan).

/// A logged-in Neptun session, kept in the Keychain. No password: the user logs in on Neptun's own page.
struct NeptunSession: Codable, Equatable {
    var loginID: UUID?
    var institution: Institution
    var accessToken: String
    /// The cookies of the Neptun host by name (the refresh token travels in one of them).
    var cookies: [String: String]

    /// From the token's own `exp` claim (it's a JWT); a token we can't read counts as expired.
    var expiry: Date {
        let parts = accessToken.split(separator: ".")
        guard parts.count >= 2 else { return .distantPast }
        var b64 = parts[1].replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        b64 += String(repeating: "=", count: (4 - b64.count % 4) % 4)
        struct Claims: Decodable { var exp: Double }
        guard let data = Data(base64Encoded: b64), let c = try? JSONDecoder().decode(Claims.self, from: data) else { return .distantPast }
        return Date(timeIntervalSince1970: c.exp)
    }

    var cookieHeader: String { cookies.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: "; ") }

    private static let account = "neptun"

    static func load() -> NeptunSession? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: account, kSecReturnData as String: true]
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
        return try? JSONDecoder().decode(NeptunSession.self, from: data)
    }

    /// In place, like Token.save: no moment without a session for another reader.
    /// false: the Keychain didn't take it.
    @discardableResult func save() -> Bool {
        if TestFault.keychainWrites { return false }
        let find: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: Self.account]
        let value: [String: Any] = [kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
                                    kSecValueData as String: try! JSONEncoder().encode(self)]
        var status = SecItemUpdate(find as CFDictionary, value as CFDictionary)
        if status == errSecItemNotFound { status = SecItemAdd(find.merging(value) { $1 } as CFDictionary, nil) }
        if status != errSecSuccess { log.error("keychain save (neptun) failed: \(status, privacy: .public)") }
        return status == errSecSuccess
    }

    static func delete() {
        SecItemDelete([kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: account] as CFDictionary)
    }
}

/// Neptun's API with one session: renews it before it runs out (one renewal at a time) and after a 401.
actor NeptunClient {
    /// Where the logged-in session lives (the Keychain in the app): shared by the app's and the background task's clients.
    struct Store: Sendable {
        var load: @Sendable () -> NeptunSession?
        var save: @Sendable (NeptunSession) -> Bool
        static let keychain = Store(load: { NeptunSession.load() }, save: { $0.save() })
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
        var r = URLRequest(url: s.institution.api.appendingPathComponent("Account/GetNewTokens"), timeoutInterval: 30)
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
                guard var current = store.load(), current.loginID == sent.loginID,
                      current.accessToken == sent.accessToken else { return }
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

/// One renewal per session at a time, whichever client asks (the app's and the background task's have their own).
actor NeptunRenewals {
    static let shared = NeptunRenewals()
    private struct Key: Hashable { let login: UUID?; let institution: Institution; let token: String; let persisted: Bool }
    private var running: [Key: Task<NeptunSession, Error>] = [:]

    func renew(_ s: NeptunSession, store: NeptunClient.Store?) async throws -> NeptunSession {
        if let store {
            guard let stored = store.load(), stored.loginID == s.loginID,
                  stored.institution == s.institution else { throw KretaError.reauth }
            if stored.accessToken != s.accessToken { return stored }
        }
        let key = Key(login: s.loginID, institution: s.institution, token: s.accessToken, persisted: store != nil)
        if let t = running[key] { return try await t.value }
        let task = Task { @MainActor in
            let result = try await NeptunClient.newTokens(s)
            if let store {
                guard let current = store.load(), current.loginID == s.loginID,
                      current.institution == s.institution, current.accessToken == s.accessToken else { throw KretaError.reauth }
                guard store.save(result) else { throw KretaError.storage }
            }
            return result
        }
        running[key] = task
        defer { running[key] = nil }
        return try await task.value
    }
}

/// Every answer is `{ "data": … }` (BME's client unwraps it the same way).
struct NeptunWrapped<T: Decodable>: Decodable { var data: T }

// MARK: - Response shapes (UNVERIFIED: from IdrissaMaiga/neptun-api, other universities)

/// A term in `TakenSubjects/Terms`: `value` is its id, `text` its name ("2026/27/1").
struct NeptunTerm: Decodable, Hashable {
    var value: String
    var text: String
}

/// Neptun as a school system for the store.
final class NeptunProvider: SchoolProvider {
    let client: NeptunClient
    /// The mailbox's first page only (paging UNVERIFIED): the list says so when it's full.
    static let messagePage = 50
    /// Exams aren't downloaded yet (the answer's shape is unverified): an empty list isn't "no exams" then.
    static func examsEmptyText(demo: Bool) -> String { demo ? "Nincs vizsgád" : "A vizsgák még nem jönnek át a Neptunból" }
    static func onlyNewest(_ messages: [Message]) -> Bool { messages.filter { $0.source == "m" }.count >= messagePage }

    init(session: NeptunSession) { client = NeptunClient(session: session, store: .keychain) }

    /// The terms must load; the current term's courses and results, the calendar and the messages each keep
    /// what they had when they fail.
    func fetch(old: Snapshot?) async throws -> Snapshot {
        let terms: NeptunList<NeptunTerm> = try await client.get("TakenSubjects/Terms")
        // "0. félév": a placeholder [ref]; newest first whatever order Neptun lists them in ("2026/27/1" sorts by text)
        let real = terms.items.filter { $0.value != "0" && !$0.text.hasPrefix("0") }.sorted { $0.text > $1.text }
        let semesters = real.enumerated().map { Semester(id: $1.value, name: $1.text, current: $0 == 0) }
        let monday = Date().startOfWeek, next = monday.adding(days: 7)
        // each week on its own: one failing keeps the other's new lessons
        async let thisWeek = Snapshot.soft("Calendar", nil) { [self] in try await week(monday) }
        async let nextWeek = Snapshot.soft("Calendar", nil) { [self] in try await week(next) }
        async let messages = Snapshot.soft("Messages", nil) { [client] in
            let list: NeptunList<NeptunMessage> = try await client.get("Message/GetReceivedMessages",
                query: [.init(name: "firstRow", value: "0"), .init(name: "lastRow", value: String(Self.messagePage)), .init(name: "filterType", value: "0")])
            return list.items.map(Message.init(neptun:))
        }
        var courses: [Grade] = []
        var courseListUnavailable = false
        if let term = real.first {
            if let loaded = try await Snapshot.soft("Courses", nil, { try await self.courses(term: term, old: old) }) {
                courses = loaded
            } else {
                courseListUnavailable = true
                courses = old?.courses.filter { $0.id.hasPrefix(term.value + "/") } ?? []
            }
        }
        let fetchedMessages: [Message]? = try await messages
        let weeks: [(start: Date, lessons: [Lesson]?)] = [(monday, try await thisWeek), (next, try await nextWeek)]
        let school = await client.session.institution.name

        let (msgs, sources) = Message.merge(["m": fetchedMessages], old: old)
        var s = Snapshot()
        s.studentName = old?.studentName ?? ""
        s.schoolName = school
        s.grades = courses.filter { $0.number != nil }
        s.courseListUnavailable = courseListUnavailable
        s.courses = courses
        s.lessons = weeks.flatMap { w in
            w.lessons ?? (old?.lessons ?? []).filter { $0.start >= w.start && $0.start < w.start.adding(days: 7) }
        }
        s.syncedWeeks = Set(weeks.compactMap { $0.lessons == nil ? nil : $0.start })
        s.messageList = msgs
        s.messageSources = sources
        s.semesters = semesters
        s.exams = old?.exams ?? []
        s.messageBodies = old?.messageBodies
        s.university = true
        s.updated = Date()
        return s
    }

    /// The term's courses, each with its result (one request per subject, as Neptun's own pages do).
    func courses(term: NeptunTerm, old: Snapshot?) async throws -> [Grade] {
        let answer: NeptunList<NeptunTakenSubject> = try await client.get("TakenSubjects", query: [
            .init(name: "request.termId", value: term.value), .init(name: "sortAndPage.firstRow", value: "0"),
            .init(name: "sortAndPage.lastRow", value: "1000"),
        ])
        // a row that names another term isn't this term's (rows without a term id, the known shape, are)
        let ofTerm = answer.items.filter { $0.termId == nil || $0.termId == term.value }
        guard !ofTerm.isEmpty || answer.items.isEmpty else { throw KretaError.badAnswer }  // all of another term: not a verified empty one
        // the same subject listed twice is one subject (one request, its credits once); differing credits: unknown
        var rows: [NeptunTakenSubject] = [], index: [String: Int] = [:]
        for r in ofTerm {
            if let i = index[r.subjectId] {
                if rows[i].subjectCredit != r.subjectCredit { rows[i].subjectCredit = nil }
            } else {
                index[r.subjectId] = rows.count
                rows.append(r)
            }
        }
        // Neptun gives no date for a result: the day it first shows up here (a course without one yet doesn't count)
        let seen = Dictionary(((old?.courses ?? []) + (old?.grades ?? [])).filter { $0.number != nil || $0.text != nil }
            .map { ($0.id, $0.date) }) { a, _ in a }
        let now = Date()
        let previous = Dictionary((old?.courses ?? []).map { ($0.id, $0) }) { a, _ in a }
        /// "No result yet" is an answer; a failed download isn't, and keeps the last result.
        enum Detail: Sendable { case loaded(NeptunSubjectDetails.Result?), failed }
        let detail: @Sendable (Int, NeptunTakenSubject) async throws -> (Int, Detail) = { [client] i, s in
            do {
                let d: NeptunSubjectDetails = try await client.get("SubjectCourse/GetSubjectDetails", query: [.init(name: "subjectId", value: s.subjectId)])
                return (i, .loaded(d.subjectResult))
            } catch let failure as KretaError where failure == .reauth || failure == .storage {
                throw failure
            } catch where isCancellation(error) {
                throw CancellationError()
            } catch {
                log.error("subject details failed, keeping the last result: \(String(describing: error), privacy: .public)")
                return (i, .failed)
            }
        }
        let results = try await withThrowingTaskGroup(of: (Int, Detail).self) { group in
            var pending = rows.enumerated().makeIterator()
            for _ in 0..<4 { if let (i, s) = pending.next() { group.addTask { try await detail(i, s) } } }  // 4 at a time
            var out = [Int: Detail]()
            while let (i, d) = try await group.next() {
                out[i] = d
                if let (i, s) = pending.next() { group.addTask { try await detail(i, s) } }
            }
            return out
        }
        return rows.enumerated().map { i, s in
            let id = "\(term.value)/\(s.subjectId)"
            let date = seen[id] ?? now
            var number = previous[id]?.number, text = previous[id]?.text, passed = previous[id]?.passed
            if case .loaded(let r) = results[i] { (number, text, passed) = (r?.resultValue, r?.resultName, r?.passed) }
            return Grade(id: id, date: date, recorded: date, subject: Subject(id: s.subjectId, raw: s.subjectName), kind: .other,
                         value: .grade, number: number, text: text, credit: s.subjectCredit, mode: s.subjectCode, kindText: term.text,
                         passed: passed)
        }
    }

    /// Classes of a week from the calendar (UNVERIFIED field names; events without times are left out).
    func week(_ start: Date) async throws -> [Lesson] {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = Calendar.hu.timeZone
        f.dateFormat = "yyyy-MM-dd'T'HH:mm:ss.000"
        let list: NeptunList<NeptunCalendarEvent> = try await client.get("Calendar/GetCalendarEvents", query: [
            .init(name: "startDate", value: f.string(from: start)), .init(name: "endDate", value: f.string(from: start.adding(days: 7))),
            .init(name: "displayClasses", value: "true"), .init(name: "displayExams", value: "false"),
            .init(name: "displayPeriods", value: "false"), .init(name: "displayTasks", value: "false"),
            .init(name: "displayOnlineMeetings", value: "false"), .init(name: "displayOtherEvents", value: "false"),
        ])
        // only the week's own days, like KRÉTA's (a server that answers more doesn't double them)
        let lessons = list.items.compactMap(Lesson.init(neptun:))
        guard list.items.isEmpty || !lessons.isEmpty else { throw KretaError.badAnswer }
        return lessons.filter { $0.start >= start && $0.start < start.adding(days: 7) }
    }
    func fullMessage(_ id: String) async throws -> String? { nil }
    func download(_ a: Attachment) async throws -> Data { throw KretaError.http(404) }
}

/// A list answer: an array, or (some endpoints) an object holding one; items that don't decode are skipped.
struct NeptunList<T: Decodable>: Decodable, @unchecked Sendable {  // decoded once, then only read
    var items: [T]

    private struct Field: CodingKey {
        let stringValue: String
        var intValue: Int? { nil }
        init(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { return nil }
    }

    init(from decoder: Decoder) throws {
        let rows: [Lossy<T>]
        if let array = try? decoder.singleValueContainer().decode([Lossy<T>].self) {
            rows = array
        } else {
            let object = try decoder.container(keyedBy: Field.self)
            let itemsKey = Field(stringValue: "items")
            if object.contains(itemsKey) {
                rows = try object.decode([Lossy<T>].self, forKey: itemsKey)
            } else {
                // Older servers may name their list differently. Only accept an unambiguous
                // nonempty list of recognizable rows. Metadata alone cannot clear the cache.
                let candidates = object.allKeys.compactMap { key in
                    try? object.decode([Lossy<T>].self, forKey: key)
                }.filter { $0.contains { $0.value != nil } }
                guard candidates.count == 1, let candidate = candidates.first else { throw KretaError.badAnswer }
                rows = candidate
            }
        }
        items = try Lossy.values(in: rows)
    }
}

struct NeptunTakenSubject: Decodable {
    var subjectId: String
    var subjectCode: String?
    var subjectName: String
    /// As sent, 2.5 included; nil when missing, null or not a number (the term's summary then says it's incomplete).
    var subjectCredit: Double?
    /// The term the row says it belongs to, when it says (a string or a number).
    var termId: String?

    private enum CodingKeys: String, CodingKey { case subjectId, subjectCode, subjectName, subjectCredit, termId }

    /// Identified by its id and name; an odd credit or code doesn't drop the subject (nor its grade).
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        subjectId = try c.decode(String.self, forKey: .subjectId)
        subjectName = try c.decode(String.self, forKey: .subjectName)
        subjectCode = (try? c.decodeIfPresent(String.self, forKey: .subjectCode)) ?? nil
        // a negative credit can't be right: unknown (the summary says incomplete), never subtracted
        subjectCredit = ((try? c.decodeIfPresent(Double.self, forKey: .subjectCredit)) ?? nil).flatMap { $0 >= 0 ? $0 : nil }
        // the shapes known: missing (or null), a string, a whole number; anything else present can't be placed in a
        // term, so the row is unreadable rather than taken as one without a term id
        if !c.contains(.termId) || (try? c.decodeNil(forKey: .termId)) == true {
            termId = nil
        } else if let text = try? c.decode(String.self, forKey: .termId) {
            termId = text
        } else if let number = try? c.decode(Int.self, forKey: .termId) {
            termId = String(number)
        } else {
            throw KretaError.badAnswer
        }
    }
}

struct NeptunSubjectDetails: Decodable {
    struct Result: Decodable {
        var resultValue: Int?; var resultName: String?; var passed: Bool?

        private enum CodingKeys: String, CodingKey { case resultValue, resultName, passed }

        /// Something to read: a grade, a pass/fail, or a text (Aláírva). An object with none of them is an unknown
        /// answer, an error, so the last result is kept rather than overwritten with nothing.
        init(from d: Decoder) throws {
            let c = try d.container(keyedBy: CodingKeys.self)
            resultValue = try c.decodeIfPresent(Int.self, forKey: .resultValue)
            // the edges' spaces, tabs and line breaks aren't part of the text; nothing left is no text
            resultName = try c.decodeIfPresent(String.self, forKey: .resultName)?.trimmingCharacters(in: .whitespacesAndNewlines)
            if resultName?.isEmpty == true { resultName = nil }
            passed = try c.decodeIfPresent(Bool.self, forKey: .passed)
            guard resultValue != nil || passed != nil || resultName != nil else { throw KretaError.badAnswer }
        }
    }
    /// nil: an explicit `"subjectResult": null`, no result yet (the shape the references show, UNVERIFIED at BME).
    var subjectResult: Result?

    private enum CodingKeys: String, CodingKey { case subjectResult }

    /// Without the field the answer is of an unknown shape: an error, so the last result is kept (not taken as none).
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        guard c.contains(.subjectResult) else { throw KretaError.badAnswer }
        subjectResult = try c.decodeIfPresent(Result.self, forKey: .subjectResult)
    }
}

struct NeptunMessage: Decodable {
    var messageId: String
    var subject: String?
    var sendDate: Date?
    var isNew: Bool?
}

/// UNVERIFIED beyond `classInstanceId`, `courseCode`, `courseType`, `rooms` ([ref]): the times and title are
/// candidates read from BME's bundle.
struct NeptunCalendarEvent: Decodable {
    var classInstanceId: String?
    var title: String?
    var start: Date?
    var end: Date?
    var location: String?
    var rooms: String?
    var courseCode: String?
}

extension Message {
    init(neptun m: NeptunMessage) {
        self.init(id: "m" + m.messageId, title: m.subject ?? "Üzenet", date: m.sendDate ?? .distantPast, html: "", unread: m.isNew == true)
    }
}

extension Lesson {
    init?(neptun e: NeptunCalendarEvent) {
        guard let start = e.start, let end = e.end, start < end else { return nil }
        let title = e.title ?? e.courseCode ?? "Óra"
        self.init(id: e.classInstanceId ?? "\(start.timeIntervalSince1970)-\(title)", start: start, end: end,
                  subject: Subject(id: e.courseCode ?? title, raw: title), name: title, room: e.location ?? e.rooms)
    }
}

/// Taking the session over from Neptun's own page after the user logged in there (NeptunLoginSheet).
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
        let own = cookies.filter { c in
            (host == domain(c) || host.hasSuffix("." + domain(c))) && (c.expiresDate ?? .distantFuture) > Date()  // expired = deleted
        }
        // one value per name: the most specific (own host over parent domain, longer path), as a browser would send first
        let byName = Dictionary(grouping: own, by: \.name).compactMapValues { same in
            same.max { (domain($0).count, $0.path.count) < (domain($1).count, $1.path.count) }?.value
        }
        return NeptunSession(institution: institution, accessToken: token, cookies: byName)
    }
}
