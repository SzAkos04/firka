import SwiftUI
import Testing
@testable import Firka

@Suite("Plakát")
struct PlakatTests {
    let day = budapest(2026, 12, 14)
    func content(_ kind: HomeLogic.Card.Kind, now: Int, room: String?) -> NowContent {
        var l = lesson("l", day: day, from: 590, subject: "informatika")
        l.room = room
        return NowContent(HomeLogic.Card(kind: kind, lesson: l, then: nil), now: day.addingTimeInterval(Double(now) * 60))
    }

    @Test("the flip cards say the minutes left, before a lesson the room; without either there are none")
    func flips() {
        #expect(Plakat.NowCard.flips(content(.lesson, now: 600, room: "121")) == ["3", "5"])
        #expect(Plakat.NowCard.flips(content(.lesson, now: 630, room: nil)) == ["5"])
        #expect(Plakat.NowCard.flips(content(.gap, now: 582, room: "F9")) == ["F", "9"])
        #expect(Plakat.NowCard.flips(content(.gap, now: 582, room: "Tornaterem 1")).isEmpty)
        #expect(Plakat.NowCard.flips(content(.before, now: 500, room: nil)).isEmpty)
    }

    @Test("a flip card's half falls to the middle line with the old character, and on from it with the new one")
    func flap() {
        #expect(Plakat.FlipCard.flap(0) == (true, 0))
        #expect(Plakat.FlipCard.flap(0.25) == (true, -45))
        #expect(Plakat.FlipCard.flap(0.5) == (false, 90))
        #expect(Plakat.FlipCard.flap(1) == (false, 0))
    }

    @Test("a long subject wraps between its words, its longest one whole")
    func wrapped() {
        #expect(Plakat.NowCard.wrapped("Magyar nyelv és irodalom", .rounded) == 36)
        let font = ThemeFont.rounded.ui(Plakat.NowCard.wrapped("Mozgóképkultúra és médiaismeret", .rounded), .black)
        #expect(("Mozgóképkultúra" as NSString).size(withAttributes: [.font: font]).width <= 286)
    }

    @Test("the counts' columns: the most common 60 high, none still a line, no grades at all no crash")
    func columns() {
        #expect(Plakat.Counts.height(71, most: 71) == 60 && Plakat.Counts.height(0, most: 71) == 4)
        #expect(Plakat.Counts.height(26, most: 52) == 30 && Plakat.Counts.height(0, most: 0) == 4)
    }

    @Test("the bar's texts are white while the field is under them")
    func covers() {
        #expect(Plakat.covers(top: 90, poster: 300) && Plakat.covers(top: -200, poster: 300))
        #expect(!Plakat.covers(top: -260, poster: 300))
        #expect(Plakat.covers(top: 98, poster: nil) && !Plakat.covers(top: 40, poster: nil))
        let scroll = Plakat.Scroll()
        scroll.moved(to: 98)
        #expect(scroll.covered && scroll.strip == 98 + Plakat.titleField)
        scroll.moved(to: -300)
        #expect(!scroll.covered && scroll.strip == 0)
        scroll.poster(endsAt: 392)
        #expect(scroll.covered, "a poster laid out after the list moved")
        scroll.moved(to: -500)
        #expect(!scroll.covered)
    }

    @Test("its texts read on its colours", arguments: ThemeTests.modes)
    func contrast(_ mode: UIUserInterfaceStyle) {
        func reads(_ what: String, _ a: Color, _ b: Color, _ least: Double = 4.5) {
            let c = ColorTests().contrast(a, b, mode)
            #expect(c >= least, "\(what): \(c)")
        }
        for (name, field) in [("Kezdőlap", Plakat.home), ("Órarend", Plakat.plan), ("Hiányzások", Plakat.absences), ("Egyebek", Plakat.more)] {
            reads("white on \(name)", .white, field)
        }
        reads("yellow on the lesson's poster", Plakat.yellow, Plakat.home)
        reads("today's number", Plakat.yellow, Plakat.plan)
        reads("on yellow", Plakat.onYellow, Plakat.yellow)
        reads("second text on yellow", Plakat.secondOnYellow, Plakat.yellow)
        reads("Órarend's tab", AppTheme.plakat.style.timetable!, AppTheme.plakat.style.card)
        for s in ["house", "envelope", "gear", "pencil", "eye.slash", "paintpalette", "rectangle.grid.1x2", "circle.lefthalf.filled"] {
            reads("the symbol \(s)", .white, Plakat.Setting.color(s))
        }
        // Jegyek's title and the status bar are iOS's own black or white
        for g in 1...5 { reads("the title on a \(g)", .primary, .grade(g)) }
    }
}
