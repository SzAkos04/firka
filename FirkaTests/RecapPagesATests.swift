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

    @Test("the growing number stops at round ones on the way, at most three, each clearly short of the real one")
    func stops() {
        #expect(RecapGrowth(166).stops == [25, 50, 100] && RecapGrowth(60).stops == [5, 10, 25] && RecapGrowth(1204).stops == [200, 400, 800])
        #expect(RecapGrowth(12).stops == [5] && RecapGrowth(3).stops.isEmpty)
        for n in 1...600 { #expect(RecapGrowth(n).stops.allSatisfy { Double($0) <= Double(n) * 0.75 }, "\(n)") }
    }

    @Test("it never shrinks, stands still at every stop for as long as it takes to believe it, and ends on the real number", arguments: [1, 3, 12, 60, 166, 1204])
    func growth(_ count: Int) {
        let g = RecapGrowth(count), steps = stride(from: 0, through: g.duration, by: 0.02).map { g.at($0) }
        #expect(g.at(0).value == 0 && g.at(g.duration).value == Double(count) && g.at(g.duration + 5).value == Double(count))
        #expect(zip(steps, steps.dropFirst()).allSatisfy { $0.value <= $1.value })
        for stop in g.stops { #expect(steps.filter { $0.value == Double(stop) }.count >= 35, "0.7 s at \(stop)") }
        #expect(g.duration < 8)
        #expect((g.at(g.duration).landed ?? 0) >= 0.3, "time for the last landing")
    }

    @Test("tally marks: drawn one after the other, four upright and the fifth across them, all inside their own square")
    func tally() throws {
        #expect(RecapTally.marks(0).isEmpty && RecapTally.marks(2.5).map(\.drawn) == [1, 1, 0.5] && RecapTally.marks(166).count == 166)
        #expect(RecapTally.marks(11).map(\.across) == [false, false, false, false, true, false, false, false, false, true, false])
        #expect(RecapTally.marks(11).map(\.bundle) == [0, 0, 0, 0, 0, 1, 1, 1, 1, 1, 2])
        for i in 0..<400 {
            let box = RecapTally.path(i, drawn: 1, side: 40).boundingRect
            #expect(box.minX >= 0 && box.minY >= 0 && box.maxX <= 40 && box.maxY <= 40, "\(i): \(box)")
            #expect(RecapTally.path(i, drawn: 0.5, side: 40).boundingRect.height < box.height, "\(i)")
        }
    }

    @Test("the title doesn't tell the number before it has grown; VoiceOver hears it")
    func untold() {
        #expect(!RecapCopy.story(.numbers, .sample).spoken.contains("164") && RecapNumbersPage.spoken(.sample) == "164 jegy")
    }

    @Test("streak: however long, the fives have all landed within 1.3 seconds")
    func landing() {
        for n in [3, 9, 25, 80] { #expect(RecapStreakPage.delay(n - 1, of: n) <= 1.3 && RecapStreakPage.delay(0, of: n) == 0) }
    }

    @Test("rhythm: the school week, the best day in colour; the weekend only with fives on it")
    func week() throws {
        let columns = { (weekday: Int, week: [Int]) in RecapRhythmPage.columns(week, best: weekday) }
        #expect(columns(3, [1, 9, 2, 3, 4, 0, 0]).map(\.label) == ["hétfő", "kedd", "szerda", "csüt.", "péntek"])
        #expect(columns(3, [1, 9, 2, 3, 4, 0, 1]).map(\.label) == ["H", "K", "Sze", "Cs", "P", "V"], "more of them, less room for each")
        #expect(columns(3, [1, 9, 2, 3, 4, 0, 0]).map(\.grade) == [nil, 5, nil, nil, nil])
        #expect(columns(1, [1, 2, 2, 3, 4, 0, 9]).map(\.count) == [1, 2, 2, 3, 4, 9] && columns(1, [1, 2, 2, 3, 4, 0, 9]).last?.grade == 5)
    }

    @Test("the first place's card counts its fives, and says nothing of them without one")
    func firstPlace() {
        let line = { (fives: Int) in RecapTopPage.fivesLine(.init(subject: Subject(id: "a", raw: "a"), average: 4, fives: fives)) }
        #expect(line(12) == "12 ötös az évben" && line(1) == "1 ötös az évben" && line(0) == nil)
    }

    /// In dark mode the words are pure white, the ground nowhere.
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

    @Test("every page fits an iPhone SE between the player's bars and its arrow, so nothing scrolls and a picture of it is whole",
          arguments: [CGFloat(375), 414], RecapPage.allCases.filter { ![.reportCard, .persona, .summary].contains($0) })
    func fits(_ width: CGFloat, _ page: RecapPage) throws {
        for (name, year) in Self.years {
            var guesses = [AnyView(RecapPageView(page: page, recap: year, motion: .still, answered: {}, again: {}))]
            if page == .guess { guesses.append(AnyView(RecapGuessPage(recap: year, motion: .still, answered: {}, guess: .constant(1)).foregroundStyle(RecapLook.fg))) }
            for view in guesses {
                let r = ImageRenderer(content: view.environment(\.dynamicTypeSize, .large).environment(\.colorScheme, .dark))
                r.proposedSize = ProposedViewSize(width: width, height: 520)
                let image = try #require(r.uiImage)
                #expect(image.size.height <= 520.5 && image.size.width <= width + 1, "\(name): \(image.size)")
                #expect(try hasWhite(image), "\(page) \(name): it had to scroll")
            }
        }
    }
}
