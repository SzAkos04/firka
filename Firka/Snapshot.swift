import Foundation
import WidgetKit

/// Everything shown in the app; cached to disk so the app opens instantly and works offline.
struct Snapshot: Codable {
    var ownerID: UUID?
    var courseListUnavailable: Bool?
    var studentName = ""
    var schoolName: String?
    var grades: [Grade] = []
    var lessons: [Lesson] = []       // this week + next week
    var absences: [Absence] = []
    var homework: [Homework] = []
    var tests: [AnnouncedTest] = []
    /// As the lists give them (teacher messages shortened); `messages` adds the full texts downloaded since.
    var messageList: [Message] = []
    /// From a university's Neptun: Grades shows credits and averages, the absences tab shows exams.
    var university = false
    /// University only: the current term's courses (a grade where there is a result) and the terms.
    var courses: [Grade] = []
    var semesters: [Semester] = []
    var exams: [Exam] = []
    /// Message sources (id prefixes) that have loaded at least once: a source's first list is a baseline, not news.
    var messageSources: Set<String> = []
    var classAverages: [String: Double]?  // subject id -> class average
    var messageBodies: [String: String]?  // full message texts by message id
    var readMessageIDs: Set<String>?
    var starredMessageIDs: Set<String>?
    /// The timetable weeks (Mondays) the last sync downloaded; the others are downloaded when shown.
    var syncedWeeks: Set<Date> = []
    var updated: Date?
    /// The ids of a kind that came back empty right after it had items (KRÉTA's stale-session answer): the
    /// notifications' baseline for it until items arrive. An empty kind without an entry is verified empty.
    var knownIDs: [String: [String]]?
    /// Lists ("absences", "homework", "tests") whose download failed in the last sync: what's shown is the cached
    /// list, or nothing if there never was one. Each sync sets it anew.
    var failed: Set<String> = []
    /// Which sync this is, counting up with every sync saved: orders two syncs where `updated` can't (the file keeps
    /// whole seconds). 0: a file from before it.
    var generation = 0
    /// The optional lists ("absences", "homework", "tests") that have loaded at least once, an empty answer included:
    /// before that, a list's first download is a notification baseline, not news. nil: a file from before it.
    var loadedKinds: Set<String>?

    /// v2: the app's own models (Domain.swift). The KRÉTA-shaped cache of earlier builds is dropped, one sync refills it.
    static var file: URL { Shared.containerURL.appendingPathComponent("snapshot-v2.json") }
    private static var oldFile: URL { Shared.containerURL.appendingPathComponent("snapshot.json") }

    static func load() -> Snapshot? {
        try? FileManager.default.removeItem(at: oldFile)
        guard let data = try? Data(contentsOf: file) else { return nil }
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        guard let snapshot = try? d.decode(Snapshot.self, from: data) else { return nil }
        let owner: UUID?
        if let token = Token.load() { owner = token.loginID } else { owner = NeptunSession.load()?.loginID }
        return snapshot.ownerID == owner ? snapshot : nil
    }

    /// false: not written (the last good file stays, atomic writes leave no half file); the widget isn't updated then.
    @discardableResult func save(widget: Bool = true) -> Bool {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        do {
            if TestFault.cacheWrites { throw CocoaError(.fileWriteOutOfSpace) }
            try e.encode(self).write(to: Snapshot.file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        } catch {
            log.error("saving the cache failed: \(logSummary(error), privacy: .public)")
            return false
        }
        if widget { writeWidgetData() }
        return true
    }

    static func delete() {
        try? FileManager.default.removeItem(at: file)
        try? FileManager.default.removeItem(at: Shared.widgetFile)
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// Lessons in the form the widget and the Live Activity use.
    var widgetLessons: [WidgetLesson] {
        lessons.filter { $0.start < $0.end && !$0.isEvent && !HiddenLessons.shared.isHidden($0) }.sorted { $0.start < $1.start }.map {
            WidgetLesson(subject: $0.title, room: $0.room, start: $0.start, end: $0.end,
                         number: $0.number, cancelled: $0.cancelled, substituted: $0.substitute != nil)
        }
    }

    /// What the widget file holds: with Adatvédelem on, the subject and the room never get written.
    var widgetData: WidgetData {
        let p = Personalization.shared
        return WidgetData(lessons: widgetLessons.map { $0.masked(subject: p.hideWidgetSubject, room: p.hideWidgetRoom) },
                          syncedWeeks: syncedWeeks, updated: updated)
    }

    enum WidgetWrite: Equatable { case written, removed, failed }
    /// How the last widget write went (Adatvédelem warns when hidden details can't be confirmed gone).
    nonisolated(unsafe) static var lastWidgetWrite = WidgetWrite.written

    /// Puts the widget's file in place. When it can't be written (or encoded), the old one is removed rather than left
    /// showing what may now be hidden; only that file, never the cache. `.failed`: not even that worked.
    static func writeWidget(_ data: Data?, to url: URL,
                            write: (Data, URL) throws -> Void = { try $0.write(to: $1, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]) },
                            remove: (URL) throws -> Void = { try FileManager.default.removeItem(at: $0) }) -> WidgetWrite {
        if let data {
            do { try write(data, url); return .written } catch { log.error("widget file: \(logSummary(error), privacy: .public)") }
        }
        guard FileManager.default.fileExists(atPath: url.path) else { return .removed }
        do { try remove(url); return .removed } catch { log.error("widget file removal: \(logSummary(error), privacy: .public)"); return .failed }
    }

    /// The next good write (a refresh, a settings change) recovers after a failed one.
    @discardableResult func writeWidgetData() -> WidgetWrite {
        let result = Self.writeWidget(widgetData.encoded(), to: Shared.widgetFile)
        Self.lastWidgetWrite = result
        WidgetCenter.shared.reloadAllTimelines()
        return result
    }
}

extension Snapshot {
    /// Only the fields the first v2 builds (f87d6f8) didn't write may be missing; any other missing key is a broken file.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ownerID = try c.decodeIfPresent(UUID.self, forKey: .ownerID)
        courseListUnavailable = try c.decodeIfPresent(Bool.self, forKey: .courseListUnavailable)
        studentName = try c.decode(String.self, forKey: .studentName)
        schoolName = try c.decodeIfPresent(String.self, forKey: .schoolName)
        grades = try c.decode([Grade].self, forKey: .grades)
        lessons = try c.decode([Lesson].self, forKey: .lessons).filter { $0.isEvent || $0.start < $0.end }
        absences = try c.decode([Absence].self, forKey: .absences).map { a in  // an older build's cache: no impossible lateness
            var a = a
            a.lateMinutes = Absence.validLateMinutes(a.lateMinutes)
            return a
        }
        homework = try c.decode([Homework].self, forKey: .homework)
        tests = try c.decode([AnnouncedTest].self, forKey: .tests)
        messageList = try c.decode([Message].self, forKey: .messageList)
        university = try c.decodeIfPresent(Bool.self, forKey: .university) ?? false
        courses = try c.decodeIfPresent([Grade].self, forKey: .courses) ?? []
        semesters = try c.decodeIfPresent([Semester].self, forKey: .semesters) ?? []
        exams = try c.decodeIfPresent([Exam].self, forKey: .exams) ?? []
        messageSources = try c.decode(Set<String>.self, forKey: .messageSources)
        classAverages = try c.decodeIfPresent([String: Double].self, forKey: .classAverages)
        messageBodies = try c.decodeIfPresent([String: String].self, forKey: .messageBodies)
        readMessageIDs = try c.decodeIfPresent(Set<String>.self, forKey: .readMessageIDs)
        starredMessageIDs = try c.decodeIfPresent(Set<String>.self, forKey: .starredMessageIDs)
        updated = try c.decodeIfPresent(Date.self, forKey: .updated)
        syncedWeeks = try c.decodeIfPresent(Set<Date>.self, forKey: .syncedWeeks) ?? []  // newer than any old file: download
        knownIDs = try c.decodeIfPresent([String: [String]].self, forKey: .knownIDs)
        failed = try c.decodeIfPresent(Set<String>.self, forKey: .failed) ?? []
        generation = try c.decodeIfPresent(Int.self, forKey: .generation) ?? 0
        loadedKinds = try c.decodeIfPresent(Set<String>.self, forKey: .loadedKinds)
    }
}

extension Snapshot {
    /// Before a sync's download is saved: the owner, message state and notification baseline come from the file saved
    /// meanwhile (`saved`), else from `previous`. Foreground and background syncs both go through here.
    /// - base: the snapshot this download fell back on. A file saved by a later sync (another one finished meanwhile)
    ///   is newer than that fallback: the lists, sources and weeks this download failed take that file's copy.
    mutating func keepLocalState(previous: Snapshot, saved: Snapshot?, base: Snapshot?) {
        ownerID = previous.ownerID
        if let saved, saved.isNewer(than: base) { refill(from: saved) }
        generation = max(previous.generation, saved?.generation ?? 0, base?.generation ?? 0) + 1
        keepBodies(from: saved)
        keepBaseline(from: saved ?? previous)
    }

    /// Saved by a later sync than `base`: by generation; between two files from before generations, by time.
    func isNewer(than base: Snapshot?) -> Bool {
        guard let base else { return true }
        if generation != base.generation { return generation > base.generation }
        return (updated ?? .distantPast) > (base.updated ?? .distantPast)
    }

    /// Which optional lists have loaded at least once (a file from before `loadedKinds`: the ones its last sync didn't fail).
    var loadedHistory: Set<String> {
        loadedKinds ?? (updated == nil ? [] : Set(["absences", "homework", "tests"]).subtracting(failed))
    }

    /// The parts that failed to download, from a newer sync's copy.
    private mutating func refill(from newer: Snapshot) {
        if failed.contains("absences") { absences = newer.absences }
        if failed.contains("homework") { homework = newer.homework }
        if failed.contains("tests") { tests = newer.tests }
        if failed.contains("classAverages") { classAverages = newer.classAverages }
        if failed.contains("courses") { (courses, grades, courseListUnavailable) = (newer.courses, newer.grades, newer.courseListUnavailable) }
        for kind in failed where kind.hasPrefix("messages.") {
            let source = String(kind.dropFirst("messages.".count))
            messageList = (messageList.filter { $0.source != source } + newer.messageList.filter { $0.source == source }).sorted { $0.date > $1.date }
            if newer.messageSources.contains(source) { messageSources.insert(source) }
        }
        if let had = newer.loadedKinds { loadedKinds = (loadedKinds ?? []).union(had) }
        failed = failed.filter { newer.failed.contains($0) }  // the newer copy is itself a fallback only where it failed too
        // this sync's weeks that failed, where the newer one downloaded them
        let mine = updated.map { [$0.startOfWeek, $0.startOfWeek.adding(days: 7)] } ?? []
        for w in mine where !syncedWeeks.contains(w) && newer.syncedWeeks.contains(w) {
            let inWeek = { (l: Lesson) in l.start >= w && l.start < w.adding(days: 7) }
            lessons = lessons.filter { !inWeek($0) } + newer.lessons.filter(inWeek)
            syncedWeeks.insert(w)
        }
    }

    /// Retain message texts, read receipts and stars recorded while a sync was running.
    mutating func keepBodies(from other: Snapshot?) {
        if let more = other?.messageBodies { messageBodies = more.merging(messageBodies ?? [:]) { _, mine in mine } }
        if let read = other?.readMessageIDs { readMessageIDs = (readMessageIDs ?? []).union(read) }
        if let stars = other?.starredMessageIDs { starredMessageIDs = stars }
    }

    /// Notes a kind that came back empty right after it had items (see knownIDs).
    mutating func keepBaseline(from old: Snapshot?) {
        guard let old else { return }
        func ids(_ s: Snapshot) -> [String: [String]] {
            var all = ["grades": s.grades.map(\.id), "homework": s.homework.map(\.id), "tests": s.tests.map(\.id),
                       "absences": s.absences.map(\.id), "messages": s.messageList.map(\.id)]
            // each message source too: one can come back empty while the others still have messages
            for source in old.messageSources.union(s.messageSources) {
                all["messages." + source] = s.messageList.filter { $0.source == source }.map(\.id)
            }
            return all
        }
        let before = ids(old)
        var known: [String: [String]] = [:]
        for (kind, now) in ids(self) where now.isEmpty {
            if let was = before[kind], !was.isEmpty { known[kind] = was } else if let was = old.knownIDs?[kind] { known[kind] = was }
        }
        knownIDs = known.isEmpty ? nil : known
    }
}
