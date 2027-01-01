import Foundation

// Home's search. Local only: what this account has downloaded, as the screens show it (renames applied),
// never an unrevealed grade or a hidden lesson. Nothing is remembered, sent or downloaded for it.

struct SearchItem: Identifiable, Hashable {
    enum Kind: Int, CaseIterable, Comparable {
        case subject, room, lesson, test, homework, grade, message, teacher, absence
        static func < (a: Kind, b: Kind) -> Bool { a.rawValue < b.rawValue }
        var title: String {
            switch self {
            case .subject: "Tantárgyak"
            case .room: "Termek"
            case .lesson: "Órák"
            case .test: "Számonkérések"
            case .homework: "Házi feladatok"
            case .grade: "Jegyek"
            case .message: "Üzenetek"
            case .teacher: "Tanárok"
            case .absence: "Hiányzások"
            }
        }
    }

    /// Where a result leads: an existing page, or (a teacher) the search narrowed to them.
    enum Target: Hashable {
        case subject(Subject), lesson(Lesson), test(AnnouncedTest), homework(Homework), grade(Grade), message(Message), absence(Absence)
        case query(String)
    }

    var kind: Kind
    var id: String
    var title: String
    var subtitle: String
    /// What it can be found by, folded (`SearchLogic.fold`).
    var keys: [String]
    /// Its day, for ordering: sooner first among upcoming ones, recent first among past ones.
    var date: Date?
    var target: Target
    /// A subject's average from the visible grades (its badge, at the student's own rounding).
    var average: Double?
    /// A lesson's end: it ranks by its own times.
    var end: Date? = nil

    /// What it is, folded: its kind's own words, a changed lesson's state.
    var words: [String] {
        switch target {
        case .grade: ["jegyek"]
        case .test: ["szamonkeresek"]
        case .homework: ["hazi", "feladatok"]
        case .message: ["uzenetek"]
        case .lesson(let l) where kind == .lesson: l.cancelled ? ["elmaradt"] : l.substitute != nil ? ["helyettesites"] : []
        default: []
        }
    }
}

enum SearchLogic {
    /// Case and accents don't matter: "tortenelem" finds "Történelem", "foci" finds "Föci".
    static func fold(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .hu)
    }

    /// How students say subjects: each also finds the full name. "Infó" is Informatika, or Digitális kultúra
    /// where that's its name now.
    static let aliases: [String: [String]] = Dictionary(uniqueKeysWithValues: [
        ("matek", ["matematika"]), ("töri", ["történelem"]), ("föci", ["földrajz"]), ("biosz", ["biológia"]),
        ("tesi", ["testnevelés"]), ("infó", ["informatika", "digitális kultúra"]), ("digi", ["digitális kultúra"]),
        ("nyelvtan", ["magyar nyelv"]), ("irodalom", ["magyar irodalom", "irodalom"]), ("ofő", ["osztályfőnöki"]),
        ("média", ["mozgóképkultúra"]), ("rajz", ["vizuális kultúra"]), ("termtud", ["természettudomány"]),
        ("angol", ["angol nyelv"]), ("német", ["német nyelv"]),
    ].map { (fold($0.0), $0.1.map(fold)) })

    /// The texts of messages and homework without their HTML, which `index` asks for: worked out (and remembered, `strippingTags`)
    /// off the main thread, where a year's hold up the opening search.
    /// The bodies as `messages` shows them, but not through it: that reads the renames, which are the main actor's.
    @MainActor static func prepare(_ data: Snapshot) async {
        let texts = data.messageList.map { data.messageBodies?[$0.id] ?? $0.html } + data.homework.compactMap(\.html)
        await Task.detached(priority: .userInitiated) { for t in texts { _ = t.strippingTags } }.value
    }

    /// Everything searchable now. `lessons`: the known timetable (every downloaded week); `verified`: the weeks downloaded
    /// today (`AppStore.trustedWeeks`); `visibleGrades`: the store's, so an unrevealed grade isn't there at all, not even in
    /// an average.
    static func index(_ data: Snapshot, visibleGrades: [Grade], lessons: [Lesson], verified: Set<Date>, isHidden: (Lesson) -> Bool, now: Date) -> [SearchItem] {
        let today = now.startOfDay
        var out: [SearchItem] = []
        let shown = lessons.filter { !$0.isEvent && $0.start < $0.end && !isHidden($0) }
        let upcoming = shown.filter { $0.end > now }.sorted { $0.start < $1.start }
        let dayLessons = Array(shown.filter { $0.start >= today })
        // a lesson of a week not downloaded today: its cached copy, said once on its row
        let cached = { (l: Lesson) in verified.contains(l.start.startOfWeek) ? "" : " · korábbi adat" }

        // subjects: what's on the screens now; one only in hidden lessons stays out
        var subjects: [String: Subject] = [:], raws: [String: Set<String>] = [:]  // the timetable's name can be shorter
        for s in visibleGrades.map(\.subject) + shown.compactMap(\.subject) + data.tests.map(\.subject) + data.homework.map(\.subject)
            + data.absences.map(\.subject) {
            subjects[s.id] = subjects[s.id] ?? s
            raws[s.nameKey(university: data.university), default: []].insert(s.raw)
        }
        let gradesBySubject = Dictionary(grouping: visibleGrades, by: \.subject.id)
        for s in subjects.values {
            let g = gradesBySubject[s.id] ?? []
            let teacher = g.teacher ?? shown.last { $0.subject?.id == s.id }?.teacher
            out.append(SearchItem(kind: .subject, id: "s:" + s.id, title: s.name,
                                  subtitle: [s.name != s.raw.capitalizedFirst ? "KRÉTA: \(s.raw.capitalizedFirst)" : nil, teacher?.renamedTeacher]
                                      .compactMap { $0 }.joined(separator: " · "),
                                  keys: ([s.name, s.raw] + (raws[s.nameKey(university: data.university)] ?? [])).map(fold), date: nil, target: .subject(s), average: g.average))
        }
        // rooms: the lesson held there now, else the next one, never one that's over or cancelled; `now`
        // moves on at each lesson start and end (`nextChange`)
        for (room, ls) in Dictionary(grouping: upcoming.filter { !$0.cancelled && $0.room?.knownRoom != nil }, by: { $0.room! }) {
            let next = ls[0], on = next.start <= now
            out.append(SearchItem(kind: .room, id: "r:" + room, title: room.roomName,
                                  subtitle: (on ? "Most: " : "Legközelebb: \(HomeLogic.dayText(next.start, now: now)), ")
                                      + "\(next.number.map { "\($0). óra · " } ?? "")\(next.title)" + cached(next),
                                  keys: [room, room.roomName].map(fold), date: next.start, target: .lesson(next)))
        }
        for l in dayLessons {
            let state = l.cancelled ? " · elmarad" : l.substitute != nil ? " · helyettesítés" : ""
            out.append(SearchItem(kind: .lesson, id: "l:\(l.id)|\(l.start.timeIntervalSince1970)", title: l.title,
                                  subtitle: "\(HomeLogic.dayText(l.start, now: now)), \(l.number.map { "\($0). óra · " } ?? "")\(l.start.time)"
                                      + (l.room?.knownRoom.map { " · \($0.roomLabel)" } ?? "") + state + cached(l),
                                  keys: ([l.title, l.subject?.raw, l.room?.roomName, l.teacher, l.teacher?.renamedTeacher, l.substitute,
                                          l.substitute?.renamedTeacher] as [String?]).compactMap { $0 }.map(fold) + (l.subject.flatMap { raws[$0.nameKey(university: data.university)] } ?? []).map(fold),
                                  date: l.start, target: .lesson(l), end: l.end))
        }
        for t in data.tests {
            out.append(SearchItem(kind: .test, id: "t:" + t.id, title: t.subject.name,
                                  subtitle: "\(t.line) · \(HomeLogic.testWhen(t, lessons: lessons, verified: verified, now: now))",
                                  keys: ([t.subject.name, t.subject.raw, t.mode, t.topic, t.teacher, t.teacher?.renamedTeacher] as [String?]).compactMap { $0 }.map(fold),
                                  date: t.date, target: .test(t)))
        }
        for h in data.homework {
            out.append(SearchItem(kind: .homework, id: "h:" + h.id, title: h.subject.name,
                                  subtitle: "Határidő: \(HomeLogic.dayText(h.due, now: now).lowercased())",
                                  keys: ([h.subject.name, h.subject.raw, h.teacher, h.teacher?.renamedTeacher, (h.html ?? "").strippingTags] as [String?])
                                      .compactMap { $0 }.map(fold),
                                  date: h.due, target: .homework(h)))
        }
        for g in visibleGrades {
            out.append(SearchItem(kind: .grade, id: "g:" + g.id, title: g.subject.name,
                                  subtitle: [g.details.nilIfEmpty, g.date.hu("MMMd")].compactMap { $0 }.joined(separator: " · "),
                                  keys: ([g.subject.name, g.subject.raw, g.topic, g.mode, g.teacher, g.teacher?.renamedTeacher] as [String?]).compactMap { $0 }.map(fold),
                                  date: g.date, target: .grade(g)))
        }
        // what's downloaded already: titles, senders (as renamed, and by KRÉTA's name) and the text the list has
        let sender = Dictionary(data.messageList.map { ($0.id, $0.author) }) { a, _ in a }
        for m in data.messages {
            out.append(SearchItem(kind: .message, id: "m:" + m.id, title: m.title, subtitle: [m.author, m.date.hu("MMMd")].compactMap { $0 }.joined(separator: " · "),
                                  keys: [m.title, m.author ?? "", (sender[m.id] ?? nil) ?? "", m.html.strippingTags].map(fold), date: m.date, target: .message(m)))
        }
        // teachers: of the visible lessons, grades, tests and homework, as renamed (and by their KRÉTA name); each of those
        // items has both names among its keys, so a teacher's search finds them
        var teachers: [String: Set<String>] = [:]
        for l in shown { for t in [l.teacher, l.substitute].compactMap({ $0 }) { teachers[t, default: []].insert(l.title) } }
        for g in visibleGrades { if let t = g.teacher { teachers[t, default: []].insert(g.subject.name) } }
        for t in data.tests { if let n = t.teacher { teachers[n, default: []].insert(t.subject.name) } }
        for h in data.homework { if let n = h.teacher { teachers[n, default: []].insert(h.subject.name) } }
        for (t, subj) in teachers where !t.isEmpty {
            out.append(SearchItem(kind: .teacher, id: "p:" + t, title: t.renamedTeacher, subtitle: subj.sorted().joined(separator: ", "),
                                  keys: [t, t.renamedTeacher].map(fold), date: nil, target: .query(t.renamedTeacher)))
        }
        for a in data.absences {
            out.append(SearchItem(kind: .absence, id: "a:" + a.id, title: a.subject.name,
                                  subtitle: "\(a.date.hu("MMMd"))\(a.lessonNumber.map { ", \($0). óra" } ?? "") · \(a.late ? a.lateText : "hiányzás") · \(a.state.name.lowercased())",
                                  keys: [a.subject.name, a.subject.raw, a.late ? "késés" : "hiányzás", a.state.name].map(fold),
                                  date: a.date, target: .absence(a)))
        }
        return out
    }

    /// When the index's time-bound words go out of date: the next lesson start or end (a room's lesson now, its
    /// next), else Budapest's midnight ("Ma", "Holnap").
    static func nextChange(_ lessons: [Lesson], after now: Date) -> Date {
        let midnight = now.startOfDay.adding(days: 1)
        return lessons.flatMap { [$0.start, $0.end] }.filter { $0 > now && $0 < midnight }.min() ?? midnight
    }

    /// The results for `query`, grouped by kind, the best group first. Every word must match (a word may be a common
    /// abbreviation); a subject's or teacher's own name, then a word's start, count more than a match inside a text, and
    /// that more than the item only being of the kind a word names ("jegy", "elmarad"; from three letters on).
    static func search(_ query: String, in items: [SearchItem], now: Date) -> [(kind: SearchItem.Kind, items: [SearchItem])] {
        let terms = fold(query).split(whereSeparator: \.isWhitespace).map(String.init)
        guard !terms.isEmpty else { return [] }
        var scored: [(item: SearchItem, score: Double)] = []
        for item in items {
            var total = 0.0
            for t in terms {
                var best = ([t] + (aliases[t] ?? [])).map { score($0, item.keys) }.max() ?? 0
                if best == 0, t.count >= 3, item.words.contains(where: { $0.hasPrefix(t) }) { best = 10 }
                if best == 0 { total = 0; break }
                total += best
            }
            guard total > 0 else { continue }
            if item.kind == .subject || item.kind == .teacher || item.kind == .room { total += 30 }
            if let start = item.date, let end = item.end {
                // a lesson by its own times: on now, then the soonest to come, then the latest over; together less
                // than one step of `score`, so what matches better still comes first
                let toStart = start.timeIntervalSince(now) / 86400, sinceEnd = now.timeIntervalSince(end) / 86400
                total += toStart > 0 ? 10 + 4 / (1 + toStart) : sinceEnd < 0 ? 15 : 5 / (1 + sinceEnd)
            } else if let d = item.date {  // a day: sooner first, then the recent past
                let days = d.timeIntervalSince(now.startOfDay) / 86400
                total += days >= 0 ? max(0, 10 - days) : max(0, 5 + days / 14)
            }
            scored.append((item, total))
        }
        return Dictionary(grouping: scored, by: \.item.kind)
            .map { kind, list in (kind: kind, items: list.sorted { ($0.score, $1.item.title, $1.item.id) > ($1.score, $0.item.title, $0.item.id) }.map(\.item),
                                  top: list.map(\.score).max() ?? 0) }
            .sorted { ($0.top, -$0.kind.rawValue) > ($1.top, -$1.kind.rawValue) }
            .map { (kind: $0.kind, items: $0.items) }
    }

    /// One word against an item's keys: the whole key, its start, a word's start (also with its own dot or dash, as typed
    /// after a space: "B.", "5.", "-"), or (3+ letters) inside it.
    static func score(_ term: String, _ keys: [String]) -> Double {
        var best = 0.0
        for k in keys where mayHold(k, term) && k.contains(term) {  // first: most keys (whole messages too) don't have it
            if k == term { return 100 }
            if k.hasPrefix(term) { best = max(best, 80) }
            else if startsWord(term, in: k) { best = max(best, 55) }
            else if term.count >= 3 { best = max(best, 25) }
        }
        return best
    }

    /// Whether the term's bytes are in the key's: what isn't there needs no comparison letter by letter, which takes twenty
    /// times as long and is due for every key at every letter typed. Only for a term that is written one way: folded, a Hungarian
    /// one is plain ASCII, of which Unicode has a second ; and `.
    static func mayHold(_ key: String, _ term: String) -> Bool {
        guard term.utf8.allSatisfy({ $0 < 128 && $0 != UInt8(ascii: ";") && $0 != UInt8(ascii: "`") }) else { return true }
        return key.utf8.withContiguousStorageIfAvailable { k in
            term.utf8.withContiguousStorageIfAvailable { t in t.isEmpty || !k.isEmpty && memmem(k.baseAddress!, k.count, t.baseAddress!, t.count) != nil }
        }.flatMap { $0 } ?? true
    }

    private static let separators = Set<Character>(" ,.·()-–/")
    /// After a space, or (a term without separators of its own) after any separator.
    private static func startsWord(_ term: String, in key: String) -> Bool {
        let oneWord = !term.contains(where: separators.contains)
        var from = key.startIndex
        while let r = key.range(of: term, options: .literal, range: from..<key.endIndex) {
            guard r.lowerBound > key.startIndex else { return true }
            let before = key[key.index(before: r.lowerBound)]
            if before == " " || oneWord && separators.contains(before) { return true }
            from = key.index(after: r.lowerBound)
        }
        return false
    }
}
