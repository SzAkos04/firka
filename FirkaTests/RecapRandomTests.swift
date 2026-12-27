import SwiftUI
import Testing
@testable import Firka

extension InventedStudent {
    /// A believable year by its number, the same at every run: weak and strong, falling and climbing, with one subject or 18.
    static func random(_ seed: Int) -> InventedStudent {
        var d = Dice(state: UInt64(seed) &* 0x9E3779B97F4A7C15)
        let level = d.one([1.4, 1.8, 2.2, 2.6, 3, 3.5, 4.1, 4.8]), drift = d.one([-1.6, -0.8, 0, 0, 0.8, 1.6])
        var names = d.one([RealSubjects.primary, RealSubjects.grammar + RealSubjects.bilingual, RealSubjects.engineering + RealSubjects.computing + ["matematika", "történelem"],
                           RealSubjects.services + ["matematika", "irodalom", "angol nyelv", "testnevelés"], RealSubjects.arts + ["matematika", "magyar nyelv és irodalom"]])
        let compared = d.roll(0...4) > 0, many = d.one([3, 6, 9, 14])
        let courses = (0..<d.one([1, 2, 3, 5, 7, 9, 11, 12])).map { i -> Course in
            let name = names.remove(at: d.roll(0...names.count - 1)), own = level + Double(d.roll(-12...12)) / 10, n = d.roll(i == 0 ? 1...many : 0...many)
            let marks = (0..<n).map { k in
                (min(max(Int((own + drift * (Double(k) / Double(max(n - 1, 1)) - 0.5) + Double(d.roll(-10...10)) / 10).rounded()), 1), 5), d.roll(0...3) == 0 ? 2 : 1)
            }
            let mean = { (m: [(Int, Int)]) in Double(m.reduce(0) { $0 + $1.0 * $1.1 }) / Double(max(m.reduce(0) { $0 + $1.1 }, 1)) }
            let grade = { (m: [(Int, Int)]) in m.isEmpty ? 4 : mean(m) < 1.8 ? 1 : max(Int(mean(m).rounded()), 2) }
            let words = i > 0 && d.roll(0...11) == 0 ? d.one(["Felmentett", "Nem osztályozható", "Jól megfelelt", "Részt vett"]) : nil
            return Course(name, marks.map { "\($0.0)" + ($0.1 == 2 ? "!" : "") }.joined(separator: " "), d.roll(0...9) == 0 ? nil : grade(Array(marks.prefix((n + 1) / 2))),
                          words != nil || i > 0 && d.roll(0...14) == 0 ? nil : grade(marks), words: words, others: compared ? Double(d.roll(260...470)) / 100 : nil)
        }
        let missed = d.one([0, 0, 1, 4, 18, 40, 90, 180, 320])
        return InventedStudent("random \(seed)", name: d.one(["Kovács Anna", "Nagy-Szabó Maximilián Krisztofer", "Dr. Kiss Éva", ""]), courses,
                               from: d.roll(0...7) == 0 ? budapest(2027, 2, 8) : budapest(2026, 9, 7), to: d.roll(0...7) == 0 ? budapest(2027, 4, 23) : budapest(2027, 6, 8),
                               missed: missed, unexcused: d.roll(0...missed), lates: d.one([0, 0, 1, 6, 25]), lateMinutes: d.one([5, 12, nil]))
    }

    static let random = (1...150).map(random)
}

@Suite("Recap: random students")
@MainActor
struct RecapRandomTests {
    @Test("nothing said of a year contradicts it, repeats itself or stumbles over an article", arguments: InventedStudent.random)
    func told(_ s: InventedStudent) {
        let r = s.recap, told = s.told.map { (page: $0.page, text: $0.text.replacingOccurrences(of: "**", with: "")) }
        for (page, text) in told {
            #expect(text.range(of: "(?i)(?<![\\p{L}])a ([aáeéiíoóöőuúüű]|1[^0-9]|5)", options: .regularExpression) == nil, "\(s.about), \(page): \(text)")
            #expect(!["nil", "Optional", "  ", "..", "–"].contains(where: text.contains) && text.range(of: "(^| )0 ", options: .regularExpression) == nil, "\(s.about), \(page): \(text)")
        }
        let marks = s.data.grades.filter { $0.kind == .midYear }.compactMap(\.number)
        #expect(r.counts == (1...5).map { g in marks.filter { $0 == g }.count } && r.gradeCount == marks.count)
        #expect(r.missed.lessons == s.data.absences.filter { !$0.late }.count)

        let finals = { (kind: Grade.Kind) in Dictionary(s.data.grades.filter { $0.kind == kind }.compactMap { g in g.number.map { (g.subject.id, $0) } }) { a, _ in a } }
        let half = finals(.halfYear), changes = finals(.yearEnd).compactMap { id, end in half[id].map { end - $0 } }
        let down = changes.count { $0 < 0 }, up = changes.count { $0 > 0 }
        if down >= 3 && down >= up + 2 { #expect(![.finisher, .saver, .middle].contains(r.persona), "\(r.persona)") }
        if let best = r.top.first { #expect(!r.isFailed(best.subject)) }
        // read one after the other
        let through = Set(told.filter { $0.text.contains("végigcsinált") }.map(\.page))
        #expect(through.count <= 1, "\(through)")
    }

    @Test("the busiest month with its article, whichever it is")
    func months() {
        var r = YearRecap.sample
        let said = (1...12).map { m -> Bool in
            r.rhythm?.month = budapest(2027, m, 1)
            let text = RecapCopy.story(.rhythm, r).spoken
            return text.contains([4, 8, 10].contains(m) ? "hónapod az " : "hónapod a ")
        }
        #expect(said.allSatisfy { $0 }, "\(said)")
    }

    @Test("a name that ends in a full stop closes its sentence itself", arguments: ["IKT projektmunka I.", "Adatbázis-kezelés I."])
    func fullStop(_ raw: String) {
        var r = InventedStudent("", [.init(raw, "5 4 5", nil, 5), .init("matematika", "1 1 1", nil, 1)]).recap
        let summary = RecapCopy.story(.summary, r).spoken
        r.nemesis = .init(subject: Subject(id: "a", raw: raw), average: 4, fives: 0)
        let nemesis = RecapCopy.story(.nemesis, r).title
        #expect(summary.contains(" I.") && nemesis.hasSuffix(" I.") && !(summary + nemesis).contains(".."), "\(summary) | \(nemesis)")
    }

    @Test("every page fits the smallest phone, and every picture its margins", arguments: InventedStudent.random.prefix(30))
    func fits(_ s: InventedStudent) throws {
        let r = s.recap
        for page in r.pages where page != .reportCard || r.reportCard.count <= 8 {
            let renderer = ImageRenderer(content: RecapPageView(page: page, recap: r, motion: .still, answered: {}, again: {}, guess: .constant(page == .guess ? 3 : nil), known: true)
                .environment(\.dynamicTypeSize, .large).environment(\.colorScheme, .dark))
            renderer.proposedSize = ProposedViewSize(width: 375, height: 520)
            let image = try #require(renderer.uiImage)
            #expect(image.size.height <= 520.5 && image.size.width <= 376, "\(s.about), \(page): \(image.size)")
            #expect(try RecapShareTests.whites(#require(image.cgImage)) > 300, "\(s.about), \(page): it had to scroll")
        }
        for picture in RecapShare.pictures(r) {
            for grades in [true, false] {
                let renderer = ImageRenderer(content: RecapFinalePicture(content: RecapShare.content(picture, of: r, grades: grades)).frame(width: 360))
                renderer.proposedSize = ProposedViewSize(width: 360, height: 640)
                let height = try #require(renderer.uiImage).size.height
                #expect(height <= 640, "\(s.about), \(picture) \(grades): \(height)")
            }
        }
    }
}
