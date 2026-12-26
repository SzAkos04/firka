import Foundation

// Downloading from KRÉTA and turning it into the app's models (KretaMapping.swift).

/// KRÉTA as a school system for the store.
final class KretaProvider: SchoolProvider {
    let client: KretaClient
    init(client: KretaClient) { self.client = client }
    convenience init(token: Token) { self.init(client: KretaClient(token: token)) }

    func fetch(old: Snapshot?) async throws -> Snapshot { try await Snapshot.fetch(client, old: old) }

    func week(_ start: Date) async throws -> [Lesson] { try await client.week(start).map(Lesson.init(kreta:)) }

    /// Teacher messages (p…) come shortened in the list; the rest are whole already.
    func fullMessage(_ id: String) async throws -> String? {
        guard id.hasPrefix("p"), let n = Int(id.dropFirst()),
              let url = URL(string: "\(Kreta.messaging)/kommunikacio/postaladaelemek/\(n)") else { return nil }
        // no text (null) isn't an empty message: the list's start stays and it's asked for again next time
        guard let text = try Kreta.apiDecoder.decode(PostaladaElem.self, from: try await client.raw(url)).uzenet.szoveg else {
            throw KretaError.badAnswer
        }
        return text
    }

    /// The file, if the answer is one: a page the server sent instead (by its type or its content) isn't.
    func download(_ a: Attachment) async throws -> Data {
        let (data, type) = try await client.response(a.url, timeout: 120)
        guard Attachment.isFile(data, name: a.name, type: type) else { throw KretaError.badAnswer }
        return data
    }
}

// Writing messages: what is known of KRÉTA's side, never checked against the real server.
extension KretaProvider {
    /// The teachers must load; without the management's list the message can still go to them.
    func recipients() async throws -> [Recipient] {
        let kinds: [CimzettTipus] = try await client.list(fullURL: "\(Kreta.messaging)/adatszotarak/cimzetttipusok")
        let list: @Sendable (String, String) async throws -> [Recipient] = { [client] code, path in
            guard let kind = kinds.first(where: { $0.kod == code }) else { return [] }
            do {
                let people: [Alkalmazott] = try await client.list(fullURL: "\(Kreta.messaging)/kreta/alkalmazottak/\(path)")
                var seen = Set<Int>()
                return people.filter { !$0.nev.isEmpty && seen.insert($0.kretaAzonosito).inserted }
                    .map { Recipient(id: $0.kretaAzonosito, name: $0.nev, kind: kind) }
                    .sorted { $0.name.compare($1.name, locale: .hu) == .orderedAscending }
            } catch let e as KretaError where code != "TANAR" && e != .reauth && e != .storage {
                log.error("\(path, privacy: .public) failed: \(logSummary(e), privacy: .public)")
                return []
            }
        }
        // both at once, the teachers' answer first: their failure is the one said
        let (first, second) = (CimzettTipus.writable[0], CimzettTipus.writable[1])
        async let teachers = list(first.kod, first.path), management = list(second.kod, second.path)
        return try await teachers + management
    }

    func sentMessages() async throws -> [Message] {
        let all: [PostaladaElem] = try await client.list(fullURL: "\(Kreta.messaging)/kommunikacio/postaladaelemek/elkuldott")
        return try Snapshot.unique(all.filter { $0.isToroltElem != true }.map { p in
            var m = Message(kreta: p)
            m.unread = false
            return m
        }).sorted { $0.date > $1.date }
    }

    func send(_ draft: MessageDraft, from student: String, account: String?) async throws {
        let token = await client.token, now = Date()
        let claims = Kreta.jwtPayload(token.idToken).merging(Kreta.jwtPayload(token.accessToken)) { $1 }
        let parent = (claims["role"] as? [String] ?? [claims["role"] as? String ?? ""]).contains { $0.lowercased().hasPrefix("gondvisel") }
        let own = (claims["name"] as? String)?.nilIfEmpty
        let message = UjUzenet(cimzettLista: draft.recipients.map { .init(azonosito: $0.id, kretaAzonosito: $0.id, nev: $0.name, tipus: $0.kind) },
                               azonosito: Int(now.timeIntervalSince1970),  // any number will do
                               feladoNev: parent ? own ?? student : student.nilIfEmpty ?? own ?? "", feladoTitulus: parent ? "Szülő" : "Diák",
                               kuldesDatum: now.formatted(.iso8601),
                               targy: draft.subject.trimmingCharacters(in: .whitespacesAndNewlines),
                               szoveg: draft.text.trimmingCharacters(in: .whitespacesAndNewlines))
        try await client.post(URL(string: "\(Kreta.messaging)/kommunikacio/uzenetek")!, json: try JSONEncoder().encode(message)) {
            AppStore.account == account
        }
    }
}

extension Snapshot {
    /// Downloads everything in parallel. The student or the grades must succeed; the rest fall back to `old`, and a failed
    /// week keeps its cached lessons and is left out of `syncedWeeks`, so it's downloaded again when shown.
    static func fetch(_ c: KretaClient, old: Snapshot?) async throws -> Snapshot {
        let now = Date()
        let week = now.startOfWeek
        let schoolStart = StatsLogic.schoolYearStart(now)

        async let student = attempt("TanuloAdatlap") { try await c.get("TanuloAdatlap") as TanuloAdatlap }
        async let gradeList = attempt("Ertekelesek") { try unique(try await (c.list("Ertekelesek", complete: true) as [Ertekeles]).map(Grade.init(kreta:))) }
        async let w1 = soft("OrarendElemek") { try await c.week(week) }
        async let w2 = soft("OrarendElemek") { try await c.week(week.adding(days: 7)) }
        // the lists that count (grades, absences, homework, tests): whole and one row per id, or not loaded
        async let absences = soft("Mulasztasok") { try unique(try await (c.list("Mulasztasok", complete: true) as [Mulasztas]).map(Absence.init(kreta:))) }
        async let homework = soft("HaziFeladatok") {
            try unique(try await (c.list("HaziFeladatok", from: schoolStart, complete: true) as [HaziFeladat]).map(Homework.init(kreta:)))
        }
        async let tests = soft("BejelentettSzamonkeresek") {
            try unique(try await (c.list("BejelentettSzamonkeresek", complete: true) as [Szamonkeres]).map(AnnouncedTest.init(kreta:)))
        }
        // messages: nil when a source fails, so it keeps what it had (Message.merge); one row per id here too
        async let notices = soft("FaliujsagElemek") { try unique(try await (c.list("FaliujsagElemek") as [FaliujsagElem]).map(Message.init(kreta:))) }
        async let notes = soft("Feljegyzesek") { try unique(try await (c.list("Feljegyzesek") as [Feljegyzes]).map(Message.init(kreta:))) }
        async let inbox = soft("postaladaelemek") {
            let all: [PostaladaElem] = try await c.list(fullURL: "\(Kreta.messaging)/kommunikacio/postaladaelemek/sajat")
            return try unique(all.filter { $0.tipus?.kod == "BEERKEZETT" && $0.isToroltElem != true }.map(Message.init(kreta:)))
        }
        async let classAvg = classAverages(c)

        // one bad grade doesn't hold up the timetable: the last good grades stay, marked. Both failing: KRÉTA can't be
        // reached (or used), and the whole sync says so
        let (asked, listed) = try await (student, gradeList)
        if case .failure(let e) = asked, case .failure = listed { throw e }
        let s = try? asked.get(), g = try? listed.get()
        let fresh: [String: [Message]?] = ["n": try await notices, "f": try await notes, "p": try await inbox]
        let (messages, sources) = Message.merge(fresh, old: old)
        let averages = await classAvg
        let (lessons, synced) = try await weeks([(week, w1?.map(Lesson.init(kreta:))), (week.adding(days: 7), w2?.map(Lesson.init(kreta:)))], old: old)
        let (a, h, t) = try await (absences, homework, tests)
        var snapshot = Snapshot(studentName: s?.nev ?? old?.studentName ?? "", schoolName: s.map(\.intezmenyNev) ?? old?.schoolName, grades: g ?? old?.grades ?? [],
                                  lessons: lessons, absences: a ?? old?.absences ?? [],
                                  homework: h ?? old?.homework ?? [], tests: t ?? old?.tests ?? [],
                                  messageList: messages, messageSources: sources,
                                  classAverages: averages ?? old?.classAverages,  // keep the last known ones on failure
                                  messageBodies: old?.messageBodies, syncedWeeks: synced, updated: now)
        // what fell back on `old` (a newer sync saved meanwhile replaces it: keepLocalState), and what has ever loaded
        snapshot.failed = Set([("grades", g == nil), ("absences", a == nil), ("homework", h == nil), ("tests", t == nil), ("classAverages", averages == nil)]
            .filter(\.1).map(\.0) + fresh.filter { $0.value == nil }.map { "messages." + $0.key })
        snapshot.loadedKinds = (old?.loadedHistory ?? []).union([("grades", g != nil), ("absences", a != nil), ("homework", h != nil), ("tests", t != nil)]
            .filter(\.1).map(\.0))
        return snapshot
    }

    /// One row per id: an exact repeat counts once; two different rows under one id make the answer unreliable
    /// (neither is picked): the list fails, and what was known stays.
    static func unique<T: Identifiable & Equatable>(_ rows: [T]) throws -> [T] {
        var seen: [T.ID: T] = [:]
        return try rows.filter { r in
            guard let first = seen[r.id] else { seen[r.id] = r; return true }
            guard first == r else {
                log.error("two different rows under one id: the list stays unloaded")
                throw KretaError.badAnswer
            }
            return false
        }
    }

    /// A failed week (nil) keeps its cached lessons and isn't among the downloaded ones (`synced`).
    static func weeks(_ weeks: [(start: Date, lessons: [Lesson]?)], old: Snapshot?) -> (lessons: [Lesson], synced: Set<Date>) {
        (weeks.flatMap { w in w.lessons ?? (old?.lessons ?? []).filter { $0.isIn(week: w.start) } },
         Set(weeks.compactMap { $0.lessons == nil ? nil : $0.start }))
    }

    static func soft<T>(_ name: String, _ op: () async throws -> T) async throws -> T? {
        if case .success(let v) = try await attempt(name, op) { v } else { nil }
    }

    /// The answer or its failure; an expired login, one that couldn't be saved and a cancelled sync end the whole sync.
    static func attempt<T>(_ name: String, _ op: () async throws -> T) async throws -> Result<T, Error> {
        do {
            return .success(try await op())
        } catch let failure as KretaError where failure == .reauth || failure == .storage {
            throw failure
        } catch where isCancellation(error) {
            throw CancellationError()
        } catch {
            log.error("\(name, privacy: .public) failed, keeping cached: \(logSummary(error), privacy: .public)")
            return .failure(error)
        }
    }

    /// Optional extra: a failure here (or a school that hides class averages) must not fail the sync.
    static func classAverages(_ c: KretaClient) async -> [String: Double]? {
        do {
            let groups: [OsztalyCsoport] = try await c.get("OsztalyCsoportok")
            let tasks = Set(groups.filter { $0.isAktiv != false }
                .compactMap { $0.oktatasNevelesiFeladat?.uid?.split(separator: ",").first.map(String.init) })
            // together: they come last in a sync, which waits for them
            let answers = try await withThrowingTaskGroup(of: (String, [OsztalyAtlag]).self) { group in
                for t in tasks {
                    group.addTask {
                        // the parameter is sent twice, like firka (and the official app) do
                        let q = [URLQueryItem(name: "oktatasiNevelesiFeladatUid", value: t), URLQueryItem(name: "oktatasiNevelesiFeladatUid", value: t)]
                        return (t, try await c.list("Ertekelesek/Atlagok/OsztalyAtlagok", query: q))
                    }
                }
                return try await group.reduce(into: [:]) { $0[$1.0] = $1.1 }
            }
            var result: [String: Double] = [:]
            for t in tasks.sorted() {  // two tasks averaging one subject: the first one's, not a Set's random last
                for a in answers[t] ?? [] { if let v = a.osztalyCsoportAtlag, v > 0, result[a.tantargy.uid] == nil { result[a.tantargy.uid] = v } }
            }
            log.info("class averages: \(result.count, privacy: .public) subjects from \(tasks.count, privacy: .public) groups")
            return result
        } catch {
            log.error("class averages failed: \(logSummary(error), privacy: .public)")
            return nil
        }
    }
}
