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

    @Test("the opponent's face by the average as shown: fierce, grumpy, meek")
    @MainActor func faces() {
        #expect([1, 3.494, 3.495, 4.494, 4.495, 5].map(RecapNemesisPage.face) == ["👹", "👹", "😼", "😼", "🐹", "🐹"])
    }

    @Test("the line is drawn up to where it has got")
    func along() {
        let p = RecapB.points([2.0, 3, 2.5], in: box)
        #expect(RecapB.path(p, to: 0) == [p[0]] && RecapB.path(p, to: 1) == p)
        #expect(RecapB.path(p, to: 0.75) == [p[0], p[1], CGPoint(x: 235, y: 70)])
        #expect(RecapB.path([], to: 0.5).isEmpty)
    }

    private func recap(_ change: (inout YearRecap) -> Void) -> YearRecap {
        var r = YearRecap.sample
        change(&r)
        return r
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
