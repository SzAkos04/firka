import Foundation

extension Snapshot {
    /// The lessons, tests and homework the notifications compare, as last usable: a lesson KRÉTA lists as two
    /// different ones, one now without its room, a test now without its topic or number, a list suddenly empty all keep
    /// what was known, so the gap is no change and what it hides isn't lost.
    struct Compared: Codable {
        var lessons: [Lesson] = []
        var tests: [AnnouncedTest] = []
        var homework: [Homework] = []
    }

    var compared: Compared {
        let held = baseline ?? Compared()
        func merged<T: Identifiable>(_ rows: [T], _ held: [T]) -> [T] {
            let kept = held.byID
            return rows.isEmpty ? held : rows.map { kept[$0.id] ?? $0 }
        }
        let kept = Set(held.lessons.map(\.occurrence))
        return Compared(lessons: Lesson.certain(lessons).filter { !kept.contains($0.occurrence) } + held.lessons,
                        tests: merged(tests, held.tests), homework: merged(homework, held.homework))
    }

    private func held(from was: Compared) -> Compared? {
        var held = Compared()
        let certain = Lesson.certain(lessons), before = Dictionary(was.lessons.map { ($0.occurrence, $0) }, uniquingKeysWith: { a, _ in a })
        held.lessons = Set(lessons.map(\.occurrence)).subtracting(certain.map(\.occurrence)).compactMap { before[$0] }
            + certain.compactMap { l in
                guard let b = before[l.occurrence] else { return nil }
                let id = l.subject?.id.meaningful, owner = l.roomOwner
                var l = l
                // without its subject (or, never having had one, its name) for now: that and its room stay as they were
                if id == nil && b.subject?.id.meaningful != nil || owner == nil && b.roomOwner != nil {
                    (l.subject, l.name, l.nameIsType, l.room) = (b.subject, b.name, b.nameIsType, b.room)
                } else if l.room?.knownRoom == nil, b.room?.knownRoom != nil, owner != nil, owner == b.roomOwner {  // only its own subject's room
                    l.room = b.room
                } else { return nil }
                return l
            }
        let known = was.tests.byID
        held.tests = tests.isEmpty ? was.tests : tests.compactMap { t in
            guard let b = known[t.id] else { return nil }
            var kept = t
            kept.topic = t.topic?.spaced ?? b.topic
            kept.mode = t.mode?.spaced ?? b.mode
            kept.lessonNumber = t.lessonNumber ?? b.lessonNumber
            return (kept.topic, kept.mode, kept.lessonNumber) == (t.topic?.spaced, t.mode?.spaced, t.lessonNumber) ? nil : kept
        }
        held.homework = homework.isEmpty ? was.homework : []
        return held.lessons.isEmpty && held.tests.isEmpty && held.homework.isEmpty ? nil : held
    }

    /// A list's ids; of one that came back empty where there were items (`knownIDs`), the ones it had: it proves none gone.
    func usableIDs(_ kind: String, _ rows: [some Identifiable<String>]) -> Set<String> {
        Set(rows.isEmpty ? knownIDs?[kind] ?? [] : rows.map(\.id))
    }

    /// Notes a kind that came back empty right after it had items (see knownIDs), and what else can't be compared now.
    mutating func keepBaseline(from old: Snapshot?) {
        guard let old else { return }
        baseline = held(from: old.compared)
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

extension Lesson {
    /// One lesson: KRÉTA can use one id for a lesson on several days.
    struct Occurrence: Hashable { var id: String; var start: Date }
    var occurrence: Occurrence { Occurrence(id: id, start: start) }

    /// Whose room it is: the subject's id; without one the school system's own name for the lesson, never a
    /// rename nor the entry's type shown for want of a name. nil: neither is known, so no other room can be said to be this one's.
    var roomOwner: String? {
        subject?.id.meaningful.map { "id " + $0 } ?? (subject?.raw.spaced ?? (nameIsType == true ? nil : name?.spaced)).map { "name " + $0.lowercased() }
    }

    /// Each lesson once: one listed twice the same is one; two different ones under one id and time are left out,
    /// neither is picked, nor is one without an id (it identifies nothing). What a notification doesn't say (the topic, a linked test) is no difference.
    static func certain(_ all: [Lesson]) -> [Lesson] {
        func says(_ l: Lesson) -> Lesson {
            var l = l
            (l.topic, l.stateText, l.attendance, l.testID, l.homeworkID) = (nil, nil, nil, nil, nil)
            (l.room, l.substitute, l.teacher) = (l.room?.knownRoom?.spaced, l.substitute?.spaced, l.teacher?.spaced)
            return l
        }
        let rows = Dictionary(grouping: all, by: \.occurrence)
        var seen: Set<Occurrence> = []
        return all.filter { l in
            guard l.id.meaningful != nil, seen.insert(l.occurrence).inserted, let same = rows[l.occurrence] else { return false }
            return same.count == 1 || same.allSatisfy { says($0) == says(l) }
        }
    }
}

extension Snapshot {
    /// The timetable a notification matches tests with, as the server reads it: each lesson once with the one test its rows
    /// agree on (two different ones prove neither), and the weeks whose every lesson is certain.
    var testLessons: (lessons: [Lesson], verified: Set<Date>) {
        let certain = Lesson.certain(lessons), rows = Dictionary(grouping: lessons, by: \.occurrence)
        let unsure = Set(lessons.filter { !$0.isEvent }.map(\.occurrence)).subtracting(certain.map(\.occurrence))
        return (certain.map { l in
            var l = l
            let links = Set((rows[l.occurrence] ?? []).compactMap(\.testID).filter { $0.meaningful != nil })
            l.testID = links.count == 1 ? links.first : nil
            if l.subject?.id.meaningful == nil { l.subject = nil }  // a blank id is no subject to match by
            return l
        }, syncedWeeks.subtracting(unsure.map(\.start.startOfWeek)))
    }
}
