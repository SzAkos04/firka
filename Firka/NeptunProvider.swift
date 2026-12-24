import Foundation

// The university's data for the store (NEPTUN_PLAN.md). The session, client and login are in Neptun.swift.

final class NeptunProvider: SchoolProvider {
    let client: NeptunClient
    /// The mailbox's first page only (paging UNVERIFIED): the list says so when it's full.
    static let messagePage = 50
    /// Exams aren't downloaded yet (the answer's shape is unverified): an empty list isn't "no exams" then.
    static func examsEmptyText(demo: Bool) -> String { demo ? "Nincs vizsgád" : "A vizsgák egyelőre csak a Neptunban érhetők el." }
    static func onlyNewest(_ messages: [Message]) -> Bool { messages.filter { $0.source == "m" }.count >= messagePage }

    init(session: NeptunSession) { client = NeptunClient(session: session, store: .keychain) }

    /// The terms must load; the rest each keep what they had when they fail.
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
        // without the course list the results didn't come either: "grades" too, so no first-sync baseline is taken from nothing
        s.failed = Set((courseListUnavailable ? ["courses", "grades"] : []) + (fetchedMessages == nil ? ["messages.m"] : [])
            + (courses.contains { $0.resultUnavailable == true } ? ["courseResults"] : []))
        s.loadedKinds = (old?.loadedHistory ?? []).union(courseListUnavailable ? [] : ["grades"])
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
        // a subject listed twice is one subject; differing credits: unknown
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
                log.error("subject details failed, keeping the last result: \(logSummary(error), privacy: .public)")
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
            var number = previous[id]?.number, text = previous[id]?.text, passed = previous[id]?.passed, unavailable: Bool? = true
            if case .loaded(let r) = results[i] { (number, text, passed, unavailable) = (r?.resultValue, r?.resultName, r?.passed, nil) }
            return Grade(id: id, date: date, recorded: date, subject: Subject(id: s.subjectId, raw: s.subjectName), kind: .other,
                         value: .grade, number: number, text: text, credit: s.subjectCredit, mode: s.subjectCode, kindText: term.text,
                         passed: passed, resultUnavailable: unavailable)
        }
    }

    /// Classes of a week from the calendar (UNVERIFIED field names; events without times are left out).
    func week(_ start: Date) async throws -> [Lesson] {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = Calendar.hu.timeZone
        f.dateFormat = "yyyy-MM-dd'T'HH:mm:ss.000"
        let list: NeptunList<Lossy<NeptunCalendarEvent>> = try await client.get("Calendar/GetCalendarEvents", query: [
            .init(name: "startDate", value: f.string(from: start)), .init(name: "endDate", value: f.string(from: start.adding(days: 7))),
            .init(name: "displayClasses", value: "true"), .init(name: "displayExams", value: "false"),
            .init(name: "displayPeriods", value: "false"), .init(name: "displayTasks", value: "false"),
            .init(name: "displayOnlineMeetings", value: "false"), .init(name: "displayOtherEvents", value: "false"),
        ])
        // only the week's own days, like KRÉTA's (a server that answers more doesn't double them)
        // all or nothing, like KRÉTA's weeks: an unreadable row, or a class without both times or of no length, may be
        // one of the week's lessons. Only a row that is no class at all (no id, no times) is left out.
        var lessons: [Lesson] = []
        for row in list.items {
            guard let e = row.value else { throw KretaError.badAnswer }
            if e.classInstanceId == nil && e.start == nil && e.end == nil { continue }
            guard let lesson = Lesson(neptun: e) else { throw KretaError.badAnswer }
            lessons.append(lesson)
        }
        guard list.items.isEmpty || !lessons.isEmpty else { throw KretaError.badAnswer }
        return lessons.filter { $0.start >= start && $0.start < start.adding(days: 7) }
    }
    func fullMessage(_ id: String) async throws -> String? { nil }
    func download(_ a: Attachment) async throws -> Data { throw KretaError.http(404) }
}

// MARK: - Response shapes (UNVERIFIED: from IdrissaMaiga/neptun-api, other universities)

/// A term in `TakenSubjects/Terms`: `value` is its id, `text` its name ("2026/27/1").
struct NeptunTerm: Decodable, Hashable {
    var value: String
    var text: String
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
                // Older servers may name their list differently: accept only one unambiguous, nonempty list of known rows.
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
        // a negative credit is unknown, never subtracted
        subjectCredit = ((try? c.decodeIfPresent(Double.self, forKey: .subjectCredit)) ?? nil).flatMap { $0 >= 0 ? $0 : nil }
        // known shapes: missing, null, a string, a whole number; anything else makes the row unreadable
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

        /// A grade, a pass/fail or a text (Aláírva); with none of them it's an unknown answer and the last result stays.
        init(from d: Decoder) throws {
            let c = try d.container(keyedBy: CodingKeys.self)
            resultValue = try c.decodeIfPresent(Int.self, forKey: .resultValue)
            // surrounding whitespace isn't text; nothing left is no text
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

/// UNVERIFIED beyond `classInstanceId`, `courseCode`, `courseType`, `rooms`: times and title come from BME's bundle.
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
