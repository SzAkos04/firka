import SwiftUI
import Testing
@testable import Firka

@Suite("Negyvenöt: ticks, ruler, scale and squares")
struct NegyvenotTests {
    @Test("a lesson has a tick a minute, one over an hour every second; those left are lit")
    func lessonDial() {
        #expect(Dial(minutes: 45, left: 35, bell: nil) == .make(45, 35))
        #expect(Dial(minutes: 40, left: 40, bell: nil) == .make(40, 40))
        #expect(Dial(minutes: 60, left: 1, bell: nil) == .make(60, 1))
        #expect(Dial(minutes: 90, left: 89, bell: nil) == .make(45, 45))
        #expect(Dial(minutes: 90, left: 88, bell: nil) == .make(45, 44))
        #expect(Dial(minutes: 0, left: 0, bell: nil) == .make(1, 0), "never none")
        #expect(Dial(minutes: 45, left: 50, bell: nil) == .make(45, 45))
    }

    @Test("before a lesson its last 45 minutes count down; longer, or another day's: none lit")
    func waitingDial() {
        #expect(Dial(minutes: nil, left: nil, bell: 8) == .make(45, 8))
        #expect(Dial(minutes: nil, left: nil, bell: 45) == .make(45, 45))
        #expect(Dial(minutes: nil, left: nil, bell: 46) == .make(45, 0))
        #expect(Dial(minutes: nil, left: nil, bell: nil) == .make(45, 0))
    }

    @Test("the ticks run clockwise from the top's middle, inside the card, evenly", arguments: [CGSize(width: 390, height: 236), CGSize(width: 351, height: 700)])
    func bezel(_ size: CGSize) throws {
        let ticks = (0..<45).map { Dial.tick($0, of: 45, in: size, corner: 46) }
        #expect(try ticks.at(0).outer.x > size.width / 2 && abs(ticks.at(0).outer.y - 9) < 0.01 && abs(ticks.at(0).inner.y - 22) < 0.01)
        #expect(abs(ticks[22].outer.x - size.width / 2) < 0.01 && abs(ticks[22].outer.y - (size.height - 9)) < 0.01, "the middle one at the bottom")
        for (i, t) in ticks.enumerated() {
            #expect(CGRect(origin: .zero, size: size).insetBy(dx: 8.99, dy: 8.99).contains(t.outer), "\(i)")
            #expect(abs(hypot(t.inner.x - t.outer.x, t.inner.y - t.outer.y) - 13) < 0.01, "\(i)")
            let mirror = ticks[44 - i]
            #expect(abs(t.outer.x + mirror.outer.x - size.width) < 0.01 && abs(t.outer.y - mirror.outer.y) < 0.01, "\(i) and its mirror")
        }
        let gaps = zip(ticks, ticks.dropFirst()).map { hypot($1.outer.x - $0.outer.x, $1.outer.y - $0.outer.y) }
        #expect(try #require(gaps.min()) > #require(gaps.max()) * 0.9, "a corner's chord is a little shorter than its arc")
    }

    private let day = budapest(2026, 12, 14)
    private func rail(_ minutes: Int = 45, next: Int? = 535, now: Int) -> LessonContent.Rail {
        LessonContent.Rail(lesson("l", day: day, from: 480, minutes: minutes), next: next.map { lesson("n", day: day, from: $0) }, now: day.addingTimeInterval(Double(now) * 60))
    }

    @Test("a lesson's piece of the ruler: every five minutes, long at its bells, short in the break")
    func ruler() {
        let r = rail(now: 470), m = Ruler.marks(r, active: false)
        #expect(m.filter { !$0.pause }.count == 10 && m.filter(\.pause).count == 1)
        #expect(m.filter { !$0.pause }.map(\.length) == [22] + Array(repeating: 13, count: 8) + [22])
        #expect(m.allSatisfy { $0.state == .ahead })
        #expect(Ruler.lesson(r) == 72 && Ruler.tail(r) == 16)
        #expect(Ruler.tail(rail(next: nil, now: 470)) == 3, "the day's last: room for its bell")
        #expect(Ruler.tail(rail(next: 525, now: 470)) == 3)
        #expect(Ruler.marks(rail(47, next: nil, now: 470), active: false).count == 10, "none two minutes before the bell")
        #expect(Ruler.lesson(rail(180, next: nil, now: 470)) == 144)
    }

    @Test("on the ruler what is over is grey, the rest of the lesson on is in the accent")
    func rulerNow() {
        let m = Ruler.marks(rail(now: 490), active: true).filter { !$0.pause }
        #expect(m.map(\.state) == [.over, .over] + Array(repeating: .now, count: 8))
        #expect(Ruler.marks(rail(now: 900), active: false).allSatisfy { $0.state == .over })
        #expect(Ruler.marks(rail(next: nil, now: 900), active: false).allSatisfy { $0.state == .over })
        #expect(Ruler.isOver(rail(now: 525)) && !Ruler.isOver(rail(now: 524)))
    }

    @Test("in a break what is over of it stays under the lesson, the rest is the break's own row, a tick a minute")
    func rulerInBreak() {
        for now in 525..<545 {
            let r = rail(next: 545, now: now), under = Ruler.marks(r, active: false).filter(\.pause), row = Ruler.restMarks(r)
            #expect(under.count == max(now - 526, 0) / 5, "at \(now)")
            #expect(under.allSatisfy { $0.state == .over } && row.allSatisfy { $0.state == .now })
            let ys = row.map { $0.at * 44 }
            #expect(zip(ys, ys.dropFirst()).allSatisfy { $1 - $0 >= 6.99 } && (ys.first ?? 9) >= 4 && (ys.last ?? 0) <= 37.01, "\(now): \(ys)")
            #expect(Ruler.rest(r) == 44)
        }
        #expect(Ruler.rest(rail(next: 575, now: 525)) == 80)
        #expect(Ruler.rest(nil) == 44)
    }

    @Test("the scale: a tick a tenth, by the student's own rounding; lit up to the average")
    func scale() {
        let m = AverageScale.marks(average: 4.16, rounding: Rounding())
        #expect(m.count == 41 && m.filter(\.whole).count == 5)
        #expect(m.first { $0.mine }?.share == 0.8 && m.filter(\.lit).count == 33, "4,2")
        #expect(m.map(\.grade) == (10...50).map { Rounding().grade(Double($0) / 10) })
        #expect(AverageScale.marks(average: 4.16, rounding: Rounding(t: [0.5, 0.5, 0.5, 0.8]))[37].grade == 4)
        #expect(AverageScale.marks(average: nil, rounding: Rounding()).allSatisfy { !$0.lit && !$0.mine })
        #expect(AverageScale.share(1) == 0 && AverageScale.share(5) == 1 && AverageScale.share(3) == 0.5)
    }

    @Test("a badge's ticks: the average's tenths; none for what is no number")
    func tenths() {
        #expect(AverageScale.tenths("4,42") == 4 && AverageScale.tenths("3,95") == 9 && AverageScale.tenths("4,30") == 3)
        #expect(AverageScale.tenths("5,00") == 0 && AverageScale.tenths("–") == nil && AverageScale.tenths("?") == nil)
    }

    @Test("the grades' squares: the design's for 144, the row's width kept, hundreds in a block that stays low", arguments: [374.0, 335])
    func squares(_ width: Double) {
        #expect(GradeSquares(144, width: 374).rows == 4)
        for n in 0...900 {
            let g = GradeSquares(n, width: width), columns = (n + g.rows - 1) / g.rows
            #expect(CGFloat(columns) * g.pitch <= width + 0.01 && CGFloat(g.rows) * g.pitch <= 71 && g.pitch >= 4 && g.pitch <= 14, "\(n): \(g)")
        }
    }

    @Test("a day's number grows from thin to bold: its outlines match in every digit, and halfway it is between the two")
    func dayNumber() {
        let thin = ThemeFont.geologica.ui(32, .light), bold = ThemeFont.geologica.ui(32, .black)
        func parts(_ p: Path) -> Int { var n = 0; p.forEach { _ in n += 1 }; return n }
        /// How much of its box is ink.
        func ink(_ p: Path) -> Int { (-25...25).reduce(0) { n, x in n + (-40...10).count { p.contains(CGPoint(x: Double(x), y: Double($0))) } } }
        for text in (0...9).map(String.init) + ["28", "31"] {
            let a = Negyvenot.outline(text, thin), b = Negyvenot.outline(text, bold), half = Negyvenot.blend(a, b, 0.5)
            #expect(parts(a) == parts(b) && parts(a) > 3, "\(text)")
            #expect(Negyvenot.blend(a, b, 0).boundingRect == a.boundingRect && Negyvenot.blend(a, b, 1).boundingRect == b.boundingRect)
            #expect(ink(a) < ink(half) && ink(half) < ink(b), "\(text)")
        }
        #expect(abs(Negyvenot.outline("28", bold).boundingRect.midX) < 1.5, "centred")
    }

    @Test("the card's words for a break: its minutes to the bell, and until when a lesson lasts")
    func words() {
        let l = lesson("l", day: day, from: 590)
        func content(_ kind: HomeLogic.Card.Kind, _ now: Int) -> NowContent { NowContent(.init(kind: kind, lesson: l), now: day.addingTimeInterval(Double(now) * 60)) }
        #expect(content(.gap, 582).bell == 8 && content(.before, 500).bell == 90 && content(.free, 545).bell == 45)
        #expect(content(.lesson, 600).bell == nil && content(.nextDay, -600).bell == nil)
        #expect(content(.lesson, 600).until == "10:35-ig")
    }

    @Test("Negyvenöt's own texts read on their grounds", arguments: ThemeTests.modes)
    func contrast(_ mode: UIUserInterfaceStyle) {
        let s = AppTheme.negyvenot.style, c = ColorTests()
        for ground in [s.background, s.card] { #expect(c.contrast(Negyvenot.substitute, ground, mode) >= 4.5) }
        for ink in [Negyvenot.quiet, Negyvenot.live, s.onChip, Color(hex: 0xFF6B60)] { #expect(c.contrast(ink, s.hero, mode) >= 4.5) }
    }
}

private extension Dial {
    static func make(_ count: Int, _ lit: Int) -> Dial {
        var d = Dial(minutes: nil, left: nil, bell: nil)
        (d.count, d.lit) = (count, lit)
        return d
    }
}
