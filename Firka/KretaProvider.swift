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
              let url = URL(string: "https://eugyintezes.e-kreta.hu/api/v1/kommunikacio/postaladaelemek/\(n)") else { return nil }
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

extension Snapshot {
    /// Downloads everything in parallel. The student or the grades must succeed; the rest fall back to `old`, and a failed
    /// week keeps its cached lessons and is left out of `syncedWeeks`, so it's downloaded again when shown.
    static func fetch(_ c: KretaClient, old: Snapshot?) async throws -> Snapshot {
        let now = Date()
        let week = now.startOfWeek
        let sept1 = Calendar.hu.date(from: DateComponents(year: Calendar.hu.component(.year, from: now), month: 9, day: 1))!
        let schoolStart = sept1 > now ? Calendar.hu.date(byAdding: .year, value: -1, to: sept1)! : sept1

        async let student = attempt("TanuloAdatlap") { try await c.get("TanuloAdatlap") as TanuloAdatlap }
        async let gradeList = attempt("Ertekelesek") { try unique(try await (c.list("Ertekelesek", complete: true) as [Ertekeles]).map(Grade.init(kreta:))) }
        async let w1 = soft("OrarendElemek", nil) { try await c.week(week) }
        async let w2 = soft("OrarendElemek", nil) { try await c.week(week.adding(days: 7)) }
        // #154 the lists that count (grades, absences, homework, tests): whole and one row per id, or not loaded
        async let absences = soft("Mulasztasok", nil) { try unique(try await (c.list("Mulasztasok", complete: true) as [Mulasztas]).map(Absence.init(kreta:))) }
        async let homework = soft("HaziFeladatok", nil) {
            try unique(try await (c.list("HaziFeladatok", from: schoolStart, complete: true) as [HaziFeladat]).map(Homework.init(kreta:)))
        }
        async let tests = soft("BejelentettSzamonkeresek", nil) {
            try unique(try await (c.list("BejelentettSzamonkeresek", complete: true) as [Szamonkeres]).map(AnnouncedTest.init(kreta:)))
        }
        // messages: nil when a source fails, so it keeps what it had (Message.merge); one row per id here too (#214)
        async let notices = soft("FaliujsagElemek", nil) { try unique(try await (c.list("FaliujsagElemek") as [FaliujsagElem]).map(Message.init(kreta:))) }
        async let notes = soft("Feljegyzesek", nil) { try unique(try await (c.list("Feljegyzesek") as [Feljegyzes]).map(Message.init(kreta:))) }
        async let inbox = soft("postaladaelemek", nil) {
            let all: [PostaladaElem] = try await c.list(fullURL: "https://eugyintezes.e-kreta.hu/api/v1/kommunikacio/postaladaelemek/sajat")
            return try unique(all.filter { $0.tipus?.kod == "BEERKEZETT" && $0.isToroltElem != true }.map(Message.init(kreta:)))
        }
        async let classAvg = classAverages(c)

        // AUD-012 one bad grade doesn't hold up the timetable: the last good grades stay, marked. Both failing: KRÉTA can't be
        // reached (or used), and the whole sync says so
        let (asked, listed) = try await (student, gradeList)
        if case .failure(let e) = asked, case .failure = listed { throw e }
        let s = try? asked.get(), g = try? listed.get()
        let fresh: [String: [Message]?] = ["n": try await notices, "f": try await notes, "p": try await inbox]
        let (messages, sources) = Message.merge(fresh, old: old)
        let averages = await classAvg
        let weeks: [(start: Date, lessons: [Lesson]?)] = try await [(week, w1?.map(Lesson.init(kreta:))),
                                                                    (week.adding(days: 7), w2?.map(Lesson.init(kreta:)))]
        let (a, h, t) = try await (absences, homework, tests)
        var snapshot = Snapshot(studentName: s?.nev ?? old?.studentName ?? "", schoolName: s.map(\.intezmenyNev) ?? old?.schoolName, grades: g ?? old?.grades ?? [],
                                  lessons: weeks.flatMap { w in
                                      w.lessons ?? (old?.lessons ?? []).filter { $0.start >= w.start && $0.start < w.start.adding(days: 7) }
                                  }, absences: a ?? old?.absences ?? [],
                                  homework: h ?? old?.homework ?? [], tests: t ?? old?.tests ?? [],
                                  messageList: messages, messageSources: sources,
                                  classAverages: averages ?? old?.classAverages,  // keep the last known ones on failure
                                  messageBodies: old?.messageBodies, syncedWeeks: Set(weeks.compactMap { $0.lessons == nil ? nil : $0.start }), updated: now)
        // what fell back on `old` (a newer sync saved meanwhile replaces it: keepLocalState), and what has ever loaded
        snapshot.failed = Set([("grades", g == nil), ("absences", a == nil), ("homework", h == nil), ("tests", t == nil), ("classAverages", averages == nil)]
            .filter(\.1).map(\.0) + fresh.filter { $0.value == nil }.map { "messages." + $0.key })
        snapshot.loadedKinds = (old?.loadedHistory ?? []).union([("grades", g != nil), ("absences", a != nil), ("homework", h != nil), ("tests", t != nil)]
            .filter(\.1).map(\.0))
        return snapshot
    }

    /// #154 One row per id: an exact repeat counts once; two different rows under one id make the answer unreliable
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

    static func soft<T>(_ name: String, _ fallback: T, _ op: () async throws -> T) async throws -> T {
        if case .success(let v) = try await attempt(name, op) { v } else { fallback }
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
            var result: [String: Double] = [:]
            for t in tasks.sorted() {  // two tasks averaging one subject: the first one's, not a Set's random last (AUD-031)
                // the parameter is sent twice, like firka (and the official app) do
                let q = [URLQueryItem(name: "oktatasiNevelesiFeladatUid", value: t), URLQueryItem(name: "oktatasiNevelesiFeladatUid", value: t)]
                let avgs: [OsztalyAtlag] = try await c.list("Ertekelesek/Atlagok/OsztalyAtlagok", query: q)
                for a in avgs { if let v = a.osztalyCsoportAtlag, v > 0, result[a.tantargy.uid] == nil { result[a.tantargy.uid] = v } }
            }
            log.info("class averages: \(result.count, privacy: .public) subjects from \(tasks.count, privacy: .public) groups")
            return result
        } catch {
            log.error("class averages failed: \(logSummary(error), privacy: .public)")
            return nil
        }
    }
}
