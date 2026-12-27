import Foundation

/// The sideways week's days: each lesson placed by its real start and end on the school's clock, overlapping ones side
/// by side.
enum DayGrid {
    /// Minutes since the day's 0:00 in Budapest.
    /// `run`: which group of lessons sharing time it belongs to (they share `lanes`).
    struct Block: Equatable {
        let lesson: Lesson; let from: Int; let to: Int; let lane: Int; let lanes: Int; var run = 0
        /// How far it has got at this minute, from its first one on; nil: not on now.
        func elapsed(at now: Int) -> Int? { now >= from && now < to ? now - from : nil }
    }
    struct Layout: Equatable {
        var blocks: [Block] = []
        /// From the first lesson's whole hour to the last one's end (no empty hour after it).
        var span: ClosedRange<Int> { (blocks.map(\.from).min() ?? 0) / 60 * 60...max(blocks.map(\.to).max() ?? 0, (blocks.map(\.from).min() ?? 0) / 60 * 60) }
        /// The lesson's group: every lesson sharing time with it, chained through the others (what a tap lists).
        func group(of id: String) -> [Block] {
            guard let run = blocks.first(where: { $0.lesson.id == id })?.run else { return [] }
            return blocks.filter { $0.run == run }
        }
    }
    /// A block's least length in minutes: an end at or before its start (bad data) or a very short lesson still shows.
    static let shortest = 10

    /// Minutes since 0:00 on the school's clock.
    static func minute(_ d: Date) -> Int { let c = Calendar.hu.dateComponents([.hour, .minute], from: d); return c.hour! * 60 + c.minute! }

    /// The least points per hour: a 45-minute lesson keeps its subject and room; a longer day scrolls.
    static let leastPerHour = 56.0

    /// Points per hour so `span` fills `height`, but at least `least` (then the grid scrolls).
    static func perHour(height: Double, span: ClosedRange<Int>, least: Double) -> Double {
        span.count > 1 ? max(least, height / (Double(span.upperBound - span.lowerBound) / 60)) : least
    }
    /// Where `minute` is on a grid starting at `top`.
    static func offset(_ minute: Int, top: Int, perHour: Double) -> Double { Double(minute - top) / 60 * perHour }

    /// A subject in the upright week's narrow column: the everyday short form of the long ones, a language without
    /// "nyelv", else the whole name (no cutting on a guess).
    static func shortSubject(_ name: String) -> String {
        let words = name.split(separator: " ").map(String.init)
        guard let first = words.first else { return name }
        if first == "Magyar", words.count == 2, ["irodalom", "nyelvtan"].contains(words[1].lowercased()) { return words[1].capitalizedFirst }
        if words.count > 1, words[1] == "nyelv", first != "Idegen" { return first }
        let short = ["Matematika": "Matek", "Történelem": "Töri", "Testnevelés": "Tesi", "Informatika": "Infó", "Biológia": "Bio",
                     "Földrajz": "Föci"]
        return short[first] ?? name
    }

    static func layout(_ lessons: [Lesson]) -> Layout {
        let timed = lessons.map { l in
            let from = minute(l.start)
            let end = l.end.startOfDay > l.start.startOfDay ? 24 * 60 : minute(l.end)  // past midnight: the day's end
            return (l, from, max(end, min(from + shortest, 24 * 60)))
        }
        .sorted { ($0.1, -$0.2, $0.0.id) < ($1.1, -$1.2, $1.0.id) }  // in time order; starting together, the longer first

        var out = Layout(), run: [(Lesson, Int, Int, Int)] = [], laneEnds: [Int] = [], runEnd = 0
        func close() {
            let id = out.blocks.last.map { $0.run + 1 } ?? 0
            out.blocks += run.map { Block(lesson: $0.0, from: $0.1, to: $0.2, lane: $0.3, lanes: laneEnds.count, run: id) }
            run = []; laneEnds = []
        }
        for (l, from, to) in timed {
            if !run.isEmpty && from >= runEnd { close() }
            let lane = laneEnds.firstIndex { $0 <= from } ?? laneEnds.count
            if lane == laneEnds.count { laneEnds.append(to) } else { laneEnds[lane] = to }
            run.append((l, from, to, lane))
            runEnd = max(run.count == 1 ? to : runEnd, to)
        }
        close()
        return out
    }
}
