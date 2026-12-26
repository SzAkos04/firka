import Foundation
import Testing
@testable import Firka

@Suite("What a movement looked like")
struct MotionTests {
    /// Grey pictures of 10 × 10, `side` of them (0…1, from the left) in another grey.
    func frame(_ t: Double, _ v: Double, side: Double = 0, _ w: Double = 0) -> Motion.Frame {
        .init(time: t, pixels: (0..<100).flatMap { i in [UInt8](repeating: UInt8(255 * (Double(i % 10) / 10 < side ? w : v)), count: 3) })
    }

    @Test("a fade goes straight from the one to the other, in small steps")
    func fade() {
        let m = Motion((0...10).map { frame(Double($0) / 60, Double($0) / 10) })
        #expect(m.change == 1 && m.foreign == 0 && m.strange == 0 && abs(m.way - 1) < 0.05)
        #expect(m.largestStep < 0.15 && abs(m.seconds - 10.0 / 60) < 0.001)
    }

    @Test("a cut is one step")
    func cut() {
        let m = Motion([frame(0, 0), frame(0.02, 0), frame(0.03, 1), frame(0.05, 1)])
        #expect(m.largestStep == 1 && m.change == 1)
    }

    @Test("something else in between is a longer way, and foreign")
    func flash() {
        let m = Motion([frame(0, 0.2), frame(0.02, 1), frame(0.03, 0.4)])
        #expect(m.way > 5 && m.foreign == 1 && m.strange == 1)
    }

    @Test("a flash that ends where it began is foreign, and can be written for the test")
    func thereAndBack() throws {
        let m = Motion([frame(0, 0.2), frame(0.02, 1), frame(0.03, 0.2)])
        #expect(m.foreign == 1 && m.change == 0 && m.seconds > 0)
        #expect(try JSONDecoder().decode(Motion.self, from: JSONEncoder().encode(m)) == m)
    }

    @Test("nothing happened: no change, no steps")
    func still() {
        let m = Motion([frame(0, 0.5), frame(0.02, 0.5)])
        #expect(m.change == 0 && m.seconds == 0 && m.largestStep == 0)
        #expect(Motion([]).frames == 0)
    }

    @Test("a slide moves its edge across: many steps, the longest wait between two is told")
    func slide() {
        let m = Motion([0, 0.2, 0.4, 0.6, 0.8, 1].enumerated().map { frame($0.offset == 5 ? 0.5 : Double($0.offset) / 60, 0, side: $0.element, 1) })
        #expect(m.largestStep < 0.25 && m.foreign == 0 && m.longestGap > 0.4)
    }
}
