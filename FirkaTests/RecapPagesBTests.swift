import SwiftUI
import Testing
@testable import Firka

@Suite("Recap pages: comeback, pressure, duel, missed, nemesis")
struct RecapPagesBTests {
    private let box = CGRect(x: 10, y: 20, width: 300, height: 200)

    @Test("the comeback's line fills its box: lowest left at the bottom, highest at the top")
    func climb() {
        let p = RecapB.points([2, 3, 2.5, 4], in: box)
        #expect(p.map(\.x) == [10, 110, 210, 310])
        #expect(p.map(\.y) == [220, 120, 170, 20])
    }

    @Test("a flat line, a nearly flat one, one point and none: no division by zero, nothing outside the box",
          arguments: [[3.5, 3.5], [3.5, 3.5000001], [4], [], [2, 2, 2]])
    func flat(_ line: [Double]) {
        let p = RecapB.points(line, in: box)
        #expect(p.count == line.count)
        #expect(p.allSatisfy { $0.x.isFinite && $0.y.isFinite && $0.y >= box.minY && $0.y <= box.maxY && $0.x >= box.minX && $0.x <= box.maxX })
        #expect(p.allSatisfy { $0.y > box.maxY - 1 }, "a hair's rise isn't drawn as a mountain")
    }

    @Test("the number is as high as the line's tip: from the first value, through the dips, to the last")
    func along() {
        let line = [2.0, 3, 2.5]
        #expect([0, 0.25, 0.5, 0.75, 1].map { RecapB.value(line, at: $0) } == [2, 2.5, 3, 2.75, 2.5])
        #expect(RecapB.value(line, at: 1.2) == 2.5 && RecapB.value(line, at: -1) == 2, "a spring overshoots")
        #expect(RecapB.value([4], at: 0.5) == 4 && RecapB.value([], at: 0.5) == 0)
        let p = RecapB.points(line, in: box)
        #expect(RecapB.path(p, to: 0) == [p[0]] && RecapB.path(p, to: 1) == p)
        #expect(RecapB.path(p, to: 0.75) == [p[0], p[1], CGPoint(x: 235, y: 70)])
        #expect(RecapB.path([], to: 0.5).isEmpty)
    }

    @Test("a long name breaks at its most even space, a short one doesn't")
    func names() {
        #expect(RecapB.lines("Matematika") == "Matematika")
        #expect(RecapB.lines("Angol nyelv") == "Angol nyelv")
        #expect(RecapB.lines("Mozgóképkultúra és médiaismeret") == "Mozgóképkultúra\nés médiaismeret")
        #expect(RecapB.lines("Magyar nyelv és irodalom") == "Magyar nyelv\nés irodalom")
        #expect(RecapB.lines("Természettudománygyakorlat") == "Természettudománygyakorlat", "no space to break at")
        #expect(RecapB.lines("") == "")
    }

    @Test("the winner takes more of the arena, the more it won by; equal as shown is a tie")
    func shove() {
        #expect(RecapB.share(big: 4.333, small: 4.334) == 0.5)
        let (narrow, wide, huge) = (RecapB.share(big: 4.05, small: 4), RecapB.share(big: 4.8, small: 4), RecapB.share(big: 5, small: 1))
        #expect(0.53 < narrow && narrow < wide && wide <= huge && huge < 0.65)
        #expect(abs(RecapB.share(big: 4, small: 4.05) + narrow - 1) < 1e-9)
    }

    @Test("a hole for every lesson, inside the cheese and none over another", arguments: [1, 2, 7, 43, 214, 400])
    func holes(_ n: Int) throws {
        let size = CGSize(width: 330, height: 150), holes = RecapB.holes(n, in: size)
        #expect(holes.count == n)
        #expect(holes.allSatisfy { $0.minX >= 0 && $0.minY >= 0 && $0.maxX <= size.width && $0.maxY <= size.height && $0.width > 2 })
        for (i, a) in holes.enumerated() {
            for b in holes[(i + 1)...] { #expect(hypot(a.midX - b.midX, a.midY - b.midY) >= (a.width + b.width) / 2) }
        }
        if n > 6 { #expect(try #require(holes.map(\.width).max()) > 2 * #require(holes.map(\.width).min()), "a cheese, not a waffle") }
        #expect(holes == RecapB.holes(n, in: size), "the same at every drawing")
    }

    @Test("no holes for no lessons, a size of zero, or a year nobody could miss")
    func holesAtTheLimits() {
        #expect(RecapB.holes(0, in: CGSize(width: 330, height: 150)).isEmpty)
        #expect(RecapB.holes(9, in: .zero).isEmpty)
        #expect(RecapB.holes(400, in: CGSize(width: 10, height: 10)).count < 400, "no room: it gives up instead of trying forever")
        #expect(RecapB.holes(5000, in: CGSize(width: 330, height: 150)).count == 400)
    }

    private func recap(_ change: (inout YearRecap) -> Void) -> YearRecap {
        var r = YearRecap.sample
        change(&r)
        return r
    }

    @Test("VoiceOver hears the final values in one sentence")
    @MainActor func spoken() {
        let r = YearRecap.sample
        #expect(RecapComebackPage(recap: r, motion: .still).spoken == "Az év fordítása: Matematika. Az átlagod a mélyponton 2,67 volt, a végén 4,18.")
        #expect(RecapPressurePage(recap: r, motion: .still).spoken == "A nagydolgozataid átlaga 4,21, a kis jegyeidé 3,94. A nagydolgozatok nyertek.")
        #expect(RecapPressurePage(recap: recap { $0.pressure = .init(big: 4, small: 4) }, motion: .still).spoken.hasSuffix("Döntetlen."))
        #expect(RecapNemesisPage(recap: r, motion: .still).spoken == "Az év ellenfele: Kémia. Az átlagod 2,43.")
    }

    @Test("the lead is only told when there is one to see")
    @MainActor func lead() {
        let page = { (won: Int, lost: Int, lead: Double) in
            RecapDuelPage(recap: self.recap { $0.duel = .init(won: won, lost: lost, best: $0.top[0].subject, lead: lead) }, motion: .still)
        }
        #expect(page(7, 3, 0.56).spoken == "Te az osztályátlag ellen: 7 tárgyban jobb voltál, 3 tárgyban gyengébb. A legnagyobb előnyöd: Digitális kultúra, 0,56.")
        #expect(page(0, 9, -0.4).lead == nil && page(0, 3, 0).lead == nil)
        #expect(page(0, 0, 0.003).lead == nil, "+0,00 is no lead")
        #expect(!page(0, 9, -0.4).spoken.contains("előny"))
    }

    @Test("missed and late, each only when there was any", arguments: [
        (YearRecap.Missed(lessons: 43, lates: 9, lateMinutes: 74), "43 óráról hiányoztál. 9 alkalommal késtél, összesen 74 percet."),
        (.init(lessons: 43), "43 óráról hiányoztál. Egyszer sem késtél."),
        (.init(lates: 4, lateMinutes: 31), "Egyetlen óráról sem hiányoztál. 4 alkalommal késtél, összesen 31 percet."),
        (.init(lessons: 43, lates: 2, lateMinutes: 7, unknownLates: 1), "43 óráról hiányoztál. 2 alkalommal késtél, összesen legalább 7 percet."),
        (.init(lessons: 2, unexcused: 2, lates: 3), "2 óráról hiányoztál. 3 alkalommal késtél."),
        (.init(), "Egyetlen óráról sem hiányoztál. Egyszer sem késtél."),
    ])
    @MainActor func missed(_ m: YearRecap.Missed, _ text: String) {
        #expect(RecapMissedPage(recap: recap { $0.missed = m }, motion: .still).spoken == text)
    }

    @Test("a still page is drawn off screen, with its data at the extremes and with none",
          arguments: [RecapPage.comeback, .pressure, .duel, .missed, .nemesis])
    @MainActor func offScreen(_ page: RecapPage) {
        let none = recap { ($0.comeback, $0.pressure, $0.duel, $0.nemesis, $0.missed) = (nil, nil, nil, nil, .init()) }
        let extreme = recap {
            $0.comeback?.line = [3, 3]
            $0.duel = .init(won: 0, lost: 14, best: $0.top[0].subject, lead: -1)
            $0.missed = .init(lessons: 1200, lates: 80, lateMinutes: 0)
            $0.nemesis?.average = 5
        }
        for r in [none, extreme] {
            let view = RecapPageView(page: page, recap: r, motion: .still, answered: {}, again: {}).frame(width: 360, height: 640)
            #expect(ImageRenderer(content: view).uiImage?.size == CGSize(width: 360, height: 640))
        }
    }
}
