import SwiftUI
import Testing
@testable import Firka

private let longest = "mozgóképkultúra és médiaismeret"

private func day(_ m: Int, _ d: Int) -> Date { Calendar.hu.date(from: DateComponents(year: 2026, month: m, day: d))! }

/// The year recap's pages 1–5 and 7: what they work out, and that they fit.
@Suite("Recap pages A")
@MainActor
struct RecapPagesATests {
    @Test("marks and tiles: all of them fit the room, as large as it allows, never larger than asked")
    func grid() {
        let room = CGSize(width: 327, height: 150)
        for count in [1, 3, 9, 25, 33, 60, 200] {
            let g = RecapGrid(count, in: room, largest: 64)
            let rows = (count + g.columns - 1) / g.columns
            #expect(g.columns >= 1 && g.side > 0 && g.side <= 64)
            #expect(Double(g.columns) * g.side <= room.width + 0.01 && Double(rows) * g.side <= room.height + 0.01, "\(count)")
        }
        #expect(RecapGrid(3, in: room, largest: 64).columns == 3, "a short one stays in one row")
        #expect(RecapGrid(9, in: room, largest: 64) == RecapGrid(columns: 5, side: 64))
        #expect(RecapGrid(0, in: .zero, largest: 64).columns == 1)
    }

    @Test("numbers: homework and announced tests on one line, without the one there was none of")
    func extras() {
        #expect(RecapNumbersPage.extras(homework: 87, tests: 41) == "87 házi feladat és 41 bejelentett dolgozat")
        #expect(RecapNumbersPage.extras(homework: 0, tests: 41) == "41 bejelentett dolgozat")
        #expect(RecapNumbersPage.extras(homework: 87, tests: 0) == "87 házi feladat")
        #expect(RecapNumbersPage.extras(homework: 0, tests: 0) == nil)
    }

    @Test("guess: the bars are in proportion, the largest is whole, and no grade at all divides by nothing")
    func bars() {
        #expect(RecapGuessPage.shares([3, 14, 0, 58, 29]) == [3.0 / 58, 14.0 / 58, 0, 1, 0.5])
        #expect(RecapGuessPage.shares([0, 0, 0, 0, 0]) == [0, 0, 0, 0, 0])
    }

    @Test("guess: the winner by its name, two winners by both, more as a tie")
    func verdict() {
        #expect(RecapGuessPage.verdict([5]) == "Ötös!")
        #expect(RecapGuessPage.verdict([4, 5]) == "Négyes és ötös!")
        #expect(RecapGuessPage.verdict([1, 3, 5]) == "Holtverseny!")
        #expect(RecapGuessPage.spoken([3, 14, 31, 58, 58], [4, 5])
            == "Négyes és ötös! 3 egyes, 14 kettes, 31 hármas, 58 négyes, 58 ötös.")
    }

    @Test("top: the last place comes first, each with its own rank, and the winner isn't among them")
    func countdown() {
        let top = YearRecap.sample.top
        #expect(RecapTopPage.runnersUp(top).map(\.rank) == [2, 3, 4, 5])
        #expect(RecapTopPage.runnersUp(top).map(\.score) == Array(top.dropFirst()))
        let delays = RecapTopPage.runnersUp(top).map { RecapTopPage.delay(rank: $0.rank, of: top.count) }
        #expect(delays == delays.sorted(by: >) && delays.last == 0, "5, 4, 3, 2")
        #expect(RecapTopPage.delay(rank: 3, of: 3) == 0 && RecapTopPage.runnersUp([]).isEmpty)
    }

    @Test("streak: from when to when; a streak of one day has one date")
    func dates() {
        #expect(RecapStreakPage.dates(day(11, 3), day(11, 19)) == "nov. 3. – nov. 19.")
        #expect(RecapStreakPage.dates(day(11, 3), day(11, 3).addingTimeInterval(3600)) == "nov. 3.")
    }

    @Test("streak: however long, the fives have all landed within 1.3 seconds")
    func landing() {
        for n in [3, 9, 25, 80] { #expect(RecapStreakPage.delay(n - 1, of: n) <= 1.3 && RecapStreakPage.delay(0, of: n) == 0) }
    }

    @Test("rhythm: the school week from Monday; the weekend only when the best day is there")
    func week() {
        #expect(RecapRhythmPage.week(best: 5) == [2, 3, 4, 5, 6])
        #expect(RecapRhythmPage.week(best: 7) == [2, 3, 4, 5, 6, 7, 1])
        #expect(RecapRhythmPage.week(best: 1) == [2, 3, 4, 5, 6, 7, 1])
        #expect(RecapRhythmPage.name(2) == "hétfő" && RecapRhythmPage.name(1) == "vasárnap")
    }

    /// The hero and the lines are pure white, the page's colour nowhere.
    private func hasWhite(_ image: UIImage) throws -> Bool {
        let cg = try #require(image.cgImage)
        var pixels = [UInt8](repeating: 0, count: cg.width * cg.height * 4)
        let context = CGContext(data: &pixels, width: cg.width, height: cg.height, bitsPerComponent: 8, bytesPerRow: cg.width * 4,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        try #require(context).draw(cg, in: CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
        return stride(from: 0, to: pixels.count, by: 4).lazy.filter { pixels[$0] > 250 && pixels[$0 + 1] > 250 && pixels[$0 + 2] > 250 }.prefix(500).count == 500
    }

    /// The years that are hard to fit: no name, long names, three subjects, a tie, a long streak, a Sunday.
    static var years: [(String, YearRecap)] {
        var long = YearRecap.sample, thin = YearRecap.sample
        long.firstName = "Maximilián-Krisztofer"
        (long.gradeCount, long.counts) = (1204, [240, 241, 241, 241, 241])
        for i in [0, 1, 3] { long.top[i] = YearRecap.Score(subject: Subject(id: "long\(i)", raw: longest), average: 5, fives: 104) }
        long.streak = YearRecap.Streak(length: 25, from: day(9, 24), to: day(12, 18))
        long.rhythm?.weekday = 1
        thin.firstName = ""
        (thin.gradeCount, thin.counts, thin.homeworkCount, thin.testCount) = (10, [0, 0, 0, 5, 5], 0, 0)
        thin.top = Array(thin.top.prefix(3)).map { YearRecap.Score(subject: $0.subject, average: 2.4, fives: 0) }
        thin.streak = YearRecap.Streak(length: 3, from: day(11, 3), to: day(11, 3))
        return [("sample", .sample), ("long", long), ("thin", thin)]
    }

    @Test("every page fits an iPhone SE under the player's bars, so nothing scrolls and a picture of it is whole",
          arguments: [CGFloat(375), 414], [RecapPage.intro, .numbers, .guess, .top, .streak, .rhythm])
    func fits(_ width: CGFloat, _ page: RecapPage) throws {
        for (name, year) in Self.years {
            var guesses = [AnyView(RecapPageView(page: page, recap: year, motion: .still, answered: {}, again: {}))]
            if page == .guess { guesses.append(AnyView(RecapGuessPage(recap: year, motion: .still, answered: {}, guess: 1))) }
            for view in guesses {
                let r = ImageRenderer(content: view.environment(\.dynamicTypeSize, .large))
                r.proposedSize = ProposedViewSize(width: width, height: nil)
                let image = try #require(r.uiImage)
                #expect(image.size.height <= 590 && image.size.width <= width + 0.5, "\(name): \(image.size)")
                #expect(try hasWhite(image), "\(name): only the background")
            }
        }
    }
}
