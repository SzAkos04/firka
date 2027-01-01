import SwiftUI
import Testing
import UIKit
@testable import Firka

/// The sideways week's layout: where each lesson goes, side by side when they overlap.
@Suite("Week grid")
struct DayGridTests {
    let day = budapest(2026, 12, 7)
    func at(_ id: String, _ h: Int, _ m: Int, minutes: Int = 45) -> Lesson { lesson(id, day: day, from: h * 60 + m, minutes: minutes) }
    func lanes(_ g: DayGrid.Layout) -> [String: [Int]] {
        Dictionary(uniqueKeysWithValues: g.blocks.map { ($0.lesson.id, [$0.lane, $0.lanes]) })
    }

    @Test("a holiday's name is whole across its column, on every phone and in a week of six days")
    func holidayName() {
        let font = { UIFont.systemFont(ofSize: $0, weight: .semibold) }
        #expect("Ünnepnap".wholeSize(WeekDayOff.sizes, across: 64, font) == 12, "five days on the owner's phone")
        for title in ["Ünnepnap", "Munkaszüneti nap", "Tanítás nélküli munkanap", "Szenteste"] {
            for (phone, days) in [(414.0, 5.0), (414, 6), (375, 5), (375, 6), (320, 5), (320, 6)] {
                let width = (phone - 42) / days - 10
                guard let size = title.wholeSize(WeekDayOff.sizes, across: width, font) else {
                    #expect(title.hasPrefix("Munkaszüneti") && phone == 320 && days == 6, "\(title): \(phone) pt, \(days) days")
                    continue
                }
                #expect(title.split(separator: " ").allSatisfy { (String($0) as NSString).size(withAttributes: [.font: font(size)]).width <= width })
            }
        }
    }

    @Test("a holiday's name is in the middle of what is seen of its column: opened in the afternoon too")
    func holidayNameInSight() {
        #expect(WeekDayOff.shift(seen: -10...500, column: 300) == 0, "all of it")
        #expect(WeekDayOff.shift(seen: 100...300, column: 300) == 50, "scrolled to its end")
        #expect(WeekDayOff.shift(seen: 0...100, column: 300) == -100, "only its top")
        #expect(WeekDayOff.shift(seen: 400...500, column: 300) == 0, "none of it")
    }

    @Test("on from its first minute until its last, as in the day list")
    func elapsed() {
        let b = DayGrid.layout([at("a", 9, 50)]).blocks[0]
        #expect([589, 590, 634, 635].map { b.elapsed(at: $0) } == [nil, 0, 44, nil])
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

    /// The school's wall clock, whatever the phone's zone (the suite runs in two), on a clock-change day too.
    @Test("8:00 is 8:00 on the days the clocks change", arguments: [(2026, 3, 29), (2026, 10, 25)])
    func clockChange(_ d: (Int, Int, Int)) {
        let start = budapest(d.0, d.1, d.2, 8, 0)
        let l = Lesson(id: "x", start: start, end: start.addingTimeInterval(45 * 60))
        #expect(DayGrid.layout([l]).blocks.map { [$0.from, $0.to] } == [[480, 525]])
    }

    @Test("a tapped lesson's group: every lesson sharing time with it, chained through the others")
    func group() {
        let g = DayGrid.layout([at("a", 10, 0, minutes: 90), at("b", 10, 0, minutes: 90), at("c", 11, 0, minutes: 90),
                                at("d", 12, 15), at("e", 14, 0)])
        #expect(g.group(of: "c").map(\.lesson.id) == ["a", "b", "c", "d"], "d shares time with c only")
        #expect(g.group(of: "e").map(\.lesson.id) == ["e"])
        #expect(g.group(of: "none").isEmpty)
    }

    @Test("a week on one axis: the earliest whole hour of any day to the latest end of any day")
    func weekSpan() {
        let g = DayGrid.layout([at("mon", 8, 15, minutes: 90), lesson("wed", day: day.adding(days: 2), from: 16 * 60, minutes: 90)])
        #expect(g.span == 480...1050)
    }

    @Test("the week's hours fill the height, but never get shorter than readable",
          arguments: [(300.0, 480...1050, 300 / 9.5), (300.0, 480...1200, 26.0), (300.0, 480...480, 26.0)])
    func perHour(_ c: (Double, ClosedRange<Int>, Double)) {
        #expect(DayGrid.perHour(height: c.0, span: c.1, least: 26) == c.2)
    }

    @Test("a long day keeps a 45-minute lesson tall enough for its subject and room: the week scrolls instead")
    func longDay() {
        #expect(DayGrid.perHour(height: 300, span: 480...1020, least: DayGrid.leastPerHour) * 0.75 >= 40)
    }

    @Test("10:15 sits a quarter of the way from 10:00 to 11:00")
    func nowLine() {
        let y = { DayGrid.offset($0, top: 480, perHour: 31) }
        #expect(y(615) == 69.75)
        #expect((y(615) - y(600)) / (y(660) - y(600)) == 0.25)
    }

    @Test("nothing to lay out")
    func empty() {
        let g = DayGrid.layout([])
        #expect(g.blocks.isEmpty)
    }

    @Test("the upright week: a working Saturday is its sixth column, seven lessons and two at once fit one screen")
    func uprightWeek() {
        let seven = (0..<7).map { at("l\($0)", 8 + $0, 0) }
        let week = seven + [at("twin", 9, 0), lesson("sat", day: day.adding(days: 5), from: 8 * 60)]
        #expect(TimetableNav.days(week: day, lessonDays: TimetableNav.lessonDays(week)).count == 6)
        let monday = DayGrid.layout(seven + [at("twin", 9, 0)])
        #expect(monday.blocks.count == 8 && lanes(monday)["twin"]?[1] == 2)
        // an iPhone's height for the grid, upright: nothing to scroll
        let span = DayGrid.layout(week).span
        #expect(span == 480...885)
        #expect(DayGrid.perHour(height: 560, span: span, least: DayGrid.leastPerHour) * Double(span.count - 1) / 60 <= 560)
    }

    @Test("a narrow column's subject: the everyday short form, the language of a \"nyelv\", else the whole name",
          arguments: [("Matematika", "Matek"), ("Történelem", "Töri"), ("Testnevelés és sport", "Tesi"), ("Informatika", "Infó"),
                      ("Biológia", "Bio"), ("Földrajz", "Föci"), ("Magyar nyelv és irodalom", "Magyar"), ("Angol nyelv", "Angol"),
                      ("Magyar irodalom", "Irodalom"), ("Magyar nyelvtan", "Nyelvtan"), ("Fizika", "Fizika"),
                      ("Magyar korrepetálás", "Magyar korrepetálás"), ("Magyar fakultáció", "Magyar fakultáció"),  // whose, else?
                      ("Idegen nyelv", "Idegen nyelv"), ("Digitális kultúra", "Digitális kultúra"), ("", "")])
    func shortSubject(_ c: (String, String)) {
        #expect(DayGrid.shortSubject(c.0) == c.1)
    }
}


@MainActor @Suite("Week block names")
struct BlockLinesTests {
    let long = "Történelem és állampolgári ismeretek"  // three lines in this width

    private func picture(_ view: some View, height: CGFloat) -> Data? {
        ImageRenderer(content: view.frame(width: 100, height: height, alignment: .topLeading)).uiImage?.pngData()
    }
    private func text(_ name: String, _ limit: Int?) -> some View { Text(name).font(.system(size: 12)).lineLimit(limit) }

    @Test("a name over two lines is whole where there is room, else short: never cut")
    func neverCut() {
        let block = BlockLines(name: long, short: "Töri", lines: text)
        #expect(picture(block, height: 200) == picture(text(long, nil), height: 200), "room for every line")
        #expect(picture(block, height: 32) == picture(text("Töri", 2), height: 32), "room for two")
    }
}
