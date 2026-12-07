import Foundation
import Testing
@testable import Firka

/// The day timeline's layout: where each lesson goes, side by side when they overlap, and the free time between.
@Suite("Day timeline")
struct DayGridTests {
    let day = budapest(2026, 12, 7)
    func at(_ id: String, _ h: Int, _ m: Int, minutes: Int = 45) -> Lesson { lesson(id, day: day, from: h * 60 + m, minutes: minutes) }
    func lanes(_ g: DayGrid.Layout) -> [String: [Int]] {
        Dictionary(uniqueKeysWithValues: g.blocks.map { ($0.lesson.id, [$0.lane, $0.lanes]) })
    }

    @Test("start and end set position and length, in the school's minutes")
    func position() {
        let g = DayGrid.layout([at("a", 8, 0), at("neptun", 10, 0, minutes: 100), at("short", 13, 0, minutes: 20)])
        #expect(g.blocks.map { [$0.from, $0.to] } == [[480, 525], [600, 700], [780, 800]])
        #expect(g.span == 480...800, "from the first lesson's whole hour to the last one's end: no empty hour after it")
    }

    @Test("overlapping lessons go side by side; the whole overlapping run shares their count")
    func overlapping() {
        let g = DayGrid.layout([at("b", 8, 30), at("a", 8, 0), at("c", 9, 30)])
        #expect(lanes(g) == ["a": [0, 2], "b": [1, 2], "c": [0, 1]])
        #expect(g.blocks.map(\.lesson.id) == ["a", "b", "c"], "read in time order")
    }

    @Test("one ending as the next starts: no overlap, one lane")
    func adjacent() {
        #expect(lanes(DayGrid.layout([at("a", 8, 0), at("b", 8, 45)])) == ["a": [0, 1], "b": [0, 1]])
    }

    @Test("starting together: the longer first, a later one reuses a freed lane")
    func simultaneousStart() {
        let g = DayGrid.layout([at("short", 8, 0), at("long", 8, 0, minutes: 90), at("after", 8, 45)])
        #expect(lanes(g) == ["long": [0, 2], "short": [1, 2], "after": [1, 2]])
        #expect(g.blocks.map(\.lesson.id) == ["long", "short", "after"])
    }

    @Test("an end at or before its start still shows, at the shortest length; past midnight ends the day")
    func invalid() {
        var backwards = at("backwards", 9, 0)
        backwards.end = backwards.start.addingTimeInterval(-600)
        var late = at("late", 23, 30)
        late.end = late.start.addingTimeInterval(3600)
        let g = DayGrid.layout([backwards, at("zero", 10, 0, minutes: 0), late])
        #expect(g.blocks.map { [$0.from, $0.to] } == [[540, 540 + DayGrid.shortest], [600, 600 + DayGrid.shortest], [1410, 1440]])
    }

    @Test("a gap of half an hour or more between lessons is free time; a break isn't")
    func free() {
        let g = DayGrid.layout([at("a", 8, 0), at("b", 8, 55), at("c", 11, 0), at("d", 11, 30, minutes: 45)])
        #expect(g.free.map { [$0.from, $0.to] } == [[580, 660]])
    }

    /// The school's wall clock, whatever the phone's zone (the suite runs in two), on a clock-change day too.
    @Test("8:00 is 8:00 on the days the clocks change", arguments: [(2026, 3, 29), (2026, 10, 25)])
    func clockChange(_ d: (Int, Int, Int)) {
        let start = budapest(d.0, d.1, d.2, 8, 0)
        let l = Lesson(id: "x", start: start, end: start.addingTimeInterval(45 * 60))
        #expect(DayGrid.layout([l]).blocks.map { [$0.from, $0.to] } == [[480, 525]])
    }

    @Test("free time's length, as the pill says it", arguments: [(30, "30 p"), (60, "1 ó"), (135, "2 ó 15 p")])
    func length(_ c: (Int, String)) {
        #expect(DayGrid.length(c.0) == c.1)
    }

    @Test("nothing to lay out")
    func empty() {
        let g = DayGrid.layout([])
        #expect(g.blocks.isEmpty && g.free.isEmpty)
    }
}
