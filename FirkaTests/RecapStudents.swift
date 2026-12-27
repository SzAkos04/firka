import SwiftUI
import Testing
@testable import Firka

/// Invented students, each a whole year as KRÉTA would send it, above all the ones a good student's recap says little about.
struct InventedStudent: CustomTestStringConvertible, CustomReflectable {
    /// A subject's year: the grades in order ("1 2! 3", ! for a 200% test), the half-year and the final one, the class's average.
    struct Course {
        var name: String, marks: String, half: Int?, end: Int?, words: String?, others: Double?
        init(_ name: String, _ marks: String, _ half: Int? = nil, _ end: Int? = nil, words: String? = nil, others: Double? = nil) {
            (self.name, self.marks, self.half, self.end, self.words, self.others) = (name, marks, half, end, words, others)
        }
    }

    var about: String
    var data = Snapshot() { didSet { made = Made() } }
    /// Its recap, made once: a dozen tests go over the same two hundred students.
    private final class Made: @unchecked Sendable { var recap: YearRecap? }
    private var made = Made()
    var testDescription: String { about }
    /// Swift Testing takes every argument apart for its report: a whole school year, 17 ms for each of two hundred students in each test.
    var customMirror: Mirror { Mirror(self, children: ["about": about]) }

    init(_ about: String, name: String = "Kovács Anna", _ courses: [Course], from: Date = budapest(2026, 9, 14), to: Date = budapest(2027, 6, 4),
         finals: Date = budapest(2027, 6, 11), missed: Int = 0, unexcused: Int = 0, lates: Int = 0, lateMinutes: Int? = 5, weight: Int? = 100) {
        self.about = about
        data.studentName = name
        data.updated = finals.adding(days: 8)
        data.loadedKinds = ["absences"]
        let span = Calendar.hu.dateComponents([.day], from: from, to: to).day!
        for (i, c) in courses.enumerated() {
            let s = Subject(id: "s\(i)", raw: c.name, order: i), marks = c.marks.split(separator: " ")
            for (n, mark) in marks.enumerated() {
                var day = from.adding(days: min(span, (n * span + i * 3) / max(marks.count - 1, 1)))
                while [1, 7].contains(Calendar.hu.component(.weekday, from: day)) { day = day.adding(days: -1) }
                data.grades.append(Grade(id: "s\(i)-\(n)", date: day, recorded: day.addingTimeInterval(Double(i) * 60), subject: s, kind: .midYear, value: .grade,
                                         number: Int(mark.prefix(1)), weight: weight.map { mark.hasSuffix("!") ? 2 * $0 : $0 }))
            }
            if let half = c.half {
                let day = budapest(2027, 1, 22)
                data.grades.append(Grade(id: "s\(i)-half", date: day, recorded: day, subject: s, kind: .halfYear, value: .grade, number: half))
            }
            if c.end != nil || c.words != nil {
                data.grades.append(Grade(id: "s\(i)-end", date: finals, recorded: finals, subject: s, kind: .yearEnd, value: c.words == nil ? .grade : .text,
                                         number: c.end, text: c.words))
            }
            if let others = c.others { data.classAverages = (data.classAverages ?? [:]).merging([s.id: others]) { $1 } }
        }
        for i in 0..<(missed + lates) {
            data.absences.append(Absence(id: "a\(i)", subject: Subject(id: "s0", raw: courses[0].name, order: 0), date: from.adding(days: i * span / (missed + lates)),
                                         late: i >= missed, lateMinutes: i >= missed ? lateMinutes : nil, state: i < unexcused ? .unexcused : .excused))
        }
    }

    /// Everything revealed.
    var recap: YearRecap {
        if let known = made.recap { return known }
        let new = YearRecap.make(data, visible: data.grades)!
        made.recap = new
        return new
    }

    /// Every text the story can show this student, the page's name first; a random one of the closing lines, so all of them.
    var told: [(page: RecapPage, text: String)] {
        let r = recap
        var out: [(page: RecapPage, text: String)] = []
        for page in r.pages {
            let s = RecapCopy.story(page, r)
            var texts = [s.title] + Array(s.says.dropLast())
            texts += RecapCopy.variants(page, r)
            if page == .guess { for g in 1...5 { texts += Array(RecapCopy.story(.guess, r, guess: g).says.dropLast()) + RecapCopy.guessVariants(g, r) } }
            if page == .persona { texts += [r.persona.name, r.persona.text] }
            out += texts.map { (page, $0) }
        }
        return out
    }

    static let all = weaker + others

    static let weaker: [InventedStudent] = [
        InventedStudent("fails one subject, the rest is fine", [
            Course("matematika", "1 2 1! 2 1 1! 2 1 1!", 1, 1, others: 3.1), Course("magyar nyelv", "4 3 4! 4 5", 4, 4, others: 3.8), Course("irodalom", "4 5 4 4!", 4, 4, others: 3.9),
            Course("történelem", "3 4 3! 4 4", 3, 4, others: 3.6), Course("angol nyelv", "5 4 5! 5 4 5", 5, 5, others: 3.7), Course("digitális kultúra", "4 5 5", 4, 5, others: 4.2),
            Course("testnevelés", "5 5 4 5", 5, 5, others: 4.7)], missed: 38, lates: 4),
        InventedStudent("fails four subjects", name: "Tóth Bence", [
            Course("matematika", "1 1 2! 1 1!", 1, 1, others: 2.9), Course("fizika", "1 2 1! 1", 1, 1, others: 2.8), Course("kémia", "2 1 1! 1", 2, 1, others: 2.9),
            Course("angol nyelv", "2 1 1 2! 1", 1, 1, others: 3.4), Course("történelem", "2 2 3! 2", 2, 2, others: 3.3), Course("testnevelés", "4 3 4 5", 4, 4, others: 4.6)],
              missed: 143, unexcused: 24, lates: 17),
        InventedStudent("fails everything", name: "Varga Dávid", [
            Course("matematika", "1 1 1! 1", 1, 1, others: 2.9), Course("magyar nyelv és irodalom", "1 2 1! 1", 1, 1, others: 3.1),
            Course("történelem", "1 1 1 1!", 1, 1, others: 3), Course("angol nyelv", "1 1 2 1!", 1, 1, others: 3.2)], missed: 212, unexcused: 96),
        InventedStudent("mostly 2s, everything passed", name: "Németh Lili", [
            Course("matematika", "2 2 1! 2 3 2!", 2, 2, others: 3), Course("magyar nyelv", "2 3 2! 2", 2, 2, others: 3.4), Course("irodalom", "2 2 3! 2", 2, 2, others: 3.5),
            Course("történelem", "2 3 2! 2 2", 2, 2, others: 3.2), Course("angol nyelv", "2 2 2! 3", 2, 2, others: 3.6), Course("biológia", "3 2 2", 2, 2, others: 3.3),
            Course("testnevelés", "3 4 3", 3, 3, others: 4.5)], missed: 61, lates: 3),
        InventedStudent("not one 5 all year", name: "Kiss Márk", [
            Course("matematika", "3 2 3! 3", 3, 3, others: 3.2), Course("magyar nyelv", "3 4 3! 3", 3, 3, others: 3.4), Course("történelem", "4 3 4! 3", 3, 4, others: 3.4),
            Course("német nyelv", "3 3 2! 3", 3, 3, others: 3.5), Course("földrajz", "4 4 3", 4, 4, others: 3.6)], missed: 19),
        InventedStudent("worse all year", name: "Horváth Zsófia", [
            Course("matematika", "5 4 3! 3 2 2! 1", 4, 2, others: 3.3), Course("magyar nyelv", "5 5 4! 3 2", 5, 3, others: 3.6), Course("történelem", "4 4 3! 2 2 1", 4, 2, others: 3.4),
            Course("angol nyelv", "5 4 4! 3 3", 5, 4, others: 3.8), Course("biológia", "4 3 2! 2", 4, 2, others: 3.3)], missed: 88, unexcused: 7, lates: 9),
        InventedStudent("late recovery from failing", name: "Balogh Máté", [
            Course("matematika", "1 1 1! 2 3 3! 4 3!", 1, 2, others: 3), Course("fizika", "1 2 1! 3 3 3!", 1, 2, others: 2.9), Course("magyar nyelv", "2 2 3! 3 4", 2, 3, others: 3.5),
            Course("angol nyelv", "2 3 3! 4 4", 3, 3, others: 3.6)], missed: 27),
        InventedStudent("average under 2, passed all the same", name: "Farkas Réka", [
            Course("matematika", "1 2 1! 2 2 2", 1, 2, others: 3), Course("kémia", "2 3 2! 3", 2, 3, others: 3), Course("irodalom", "3 4 3! 4", 3, 4, others: 3.6),
            Course("angol nyelv", "3 3 4! 3", 3, 3, others: 3.6)], missed: 12),
        InventedStudent("climbed, and failed all the same", name: "Szabó Levente", [
            Course("matematika", "1 1 1! 1 2 2! 2 2", 1, 1, others: 3), Course("angol nyelv", "3 3 2! 3", 3, 3, others: 3.5), Course("történelem", "3 2 3! 3", 3, 3, others: 3.3)], missed: 44),
        InventedStudent("200+ lessons missed, a subject not assessed", name: "Papp Noémi", [
            Course("matematika", "2 2! 3", 2, nil, words: "Nem osztályozható", others: 3.1), Course("magyar nyelv", "3 3! 2", 3, 3, others: 3.6), Course("angol nyelv", "4 3!", 4, 3, others: 3.7),
            Course("rajz", "5 4", 5, 5, others: 4.4)], missed: 231, unexcused: 58, lates: 21, lateMinutes: 8),
        InventedStudent("behind the class in every subject, nothing failed", name: "Molnár Gergő", [
            Course("matematika", "3 3 3! 4", 3, 3, others: 3.9), Course("magyar nyelv", "4 3 4!", 4, 4, others: 4.3), Course("történelem", "4 4 3! 4", 4, 4, others: 4.4),
            Course("angol nyelv", "4 4 4! 5", 4, 4, others: 4.8), Course("fizika", "3 3 4!", 3, 3, others: 4.1)], missed: 14),
        InventedStudent("one very good subject, one failed", name: "Lakatos Dominik", [
            Course("matematika", "1 1 2! 1 1", 1, 1, others: 3), Course("digitális kultúra", "4 3 4", 4, 4, others: 4.1), Course("testnevelés", "3 4 3", 3, 3, others: 4.6),
            Course("angol nyelv", "3 3 4!", 3, 3, others: 3.6), Course("etika", "3 3 4", 3, 3, others: 4.5)]),
        InventedStudent("the small grades better than the big ones, both low", name: "Oláh Vivien", [
            Course("matematika", "2 1! 3 1! 2", 2, 2, others: 3), Course("fizika", "3 1! 2 2!", 2, 2, others: 3), Course("történelem", "3 2! 3 2!", 2, 2, others: 3.3)], missed: 30),
        InventedStudent("exempt from PE, low grades", name: "Simon Petra", [
            Course("testnevelés", "", nil, nil, words: "Felmentett"), Course("matematika", "2 3 2! 2", 2, 2, others: 3), Course("biológia", "3 3 3!", 3, 3, others: 3.4),
            Course("magyar nyelv", "3 2 3!", 3, 3, others: 3.5)], missed: 97, lates: 1, lateMinutes: nil),
    ]

    private static let twenty = (RealSubjects.engineering + RealSubjects.computing + ["matematika"]).enumerated().map { (i, name) -> Course in
        Course(name, "\(3 + i % 3) 4 \(3 + i % 2)! 4", 4, 3 + i % 3, others: 3.7)
    }

    static let others: [InventedStudent] = [
        InventedStudent("all 5s with conduct and diligence", name: "Dr. Nagy-Kovács Anna Mária", ["matematika", "magyar nyelv", "irodalom", "történelem", "angol nyelv", "fizika", "testnevelés"]
            .map { Course($0, "5 5 5! 5", 5, 5, others: 3.8) } as [Course] + [Course("Magatartás", "", words: "Példás"), Course("Szorgalom", "", words: "Példás")], missed: 6),
        InventedStudent("changed school in February", name: "Juhász Emma", [
            Course("matematika", "3 4 3!", nil, 3), Course("magyar nyelv", "4 4!", nil, 4), Course("angol nyelv", "5 4 5!", nil, 5), Course("történelem", "4 3!", nil, 4)],
              from: budapest(2027, 2, 8), missed: 9),
        InventedStudent("a handful of grades", name: "Takács Áron", [Course("matematika", "4", nil, 4), Course("magyar nyelv", "3", nil, 3), Course("ének-zene", "5", nil, 5)]),
        InventedStudent("words only", name: "Mészáros Lea", ["magyar nyelv és irodalom", "matematika", "környezetismeret", "ének-zene"].map { Course($0, "", words: "Jól megfelelt") }, missed: 22),
        InventedStudent("20 subjects", name: "Rácz Botond", twenty, missed: 41, lates: 6),
        InventedStudent("left school in April", name: "Fehér Csenge", [
            Course("matematika", "4 3 4! 4", 4, 4, others: 3.5), Course("magyar nyelv és irodalom", "5 4 4! 5", 4, 5, others: 3.9), Course("történelem", "4 5 4!", 5, 4, others: 3.8),
            Course("angol nyelv", "5 5 5! 4", 5, 5, others: 4.1)], to: budapest(2027, 4, 23), finals: budapest(2027, 4, 29), missed: 33),
        InventedStudent("very long names", name: "Hosszúnevű-Szentgyörgyvölgyi Maximilián", [
            Course("Asztali és mobil alkalmazások fejlesztése és tesztelése", "5 4 5! 5 4", 4, 5, others: 3.9), Course("Informatikai és távközlési alapok I.", "2 2 2! 3 4 4!", 2, 3, others: 3.6),
            Course("mozgóképkultúra és médiaismeret", "4 4 5", 4, 4, others: 4.2), Course("Az ételkészítés alapjai", "3 4 3!", 3, 3, others: 3.5)], missed: 24, lates: 11),
        InventedStudent("one subject only", [Course("angol nyelv", "3 4 4! 5", 4, 4, others: 3.8)]),
        InventedStudent("grades without weights", name: "Fodor Hanna", [Course("matematika", "4 5 3", 4, 4), Course("magyar nyelv", "5 5 5", 5, 5), Course("etika", "3 4", 4, 4)], missed: 5, weight: nil),
        InventedStudent("final grades entered in September", name: "Sipos Kristóf", [
            Course("matematika", "2 1 2! 2", 2, 2, others: 3), Course("fizika", "2 3 2!", 2, 2, others: 3), Course("angol nyelv", "3 4 3!", 3, 3, others: 3.6)],
              finals: budapest(2027, 9, 2), missed: 71),
        InventedStudent("good, one weak spot", name: "Vincze Nóra", [
            Course("kémia", "3 2 3! 3 2!", 3, 3, others: 3.1), Course("matematika", "5 4 5! 5", 5, 5, others: 3.4), Course("magyar nyelv", "5 5 4! 5", 5, 5, others: 3.8),
            Course("angol nyelv", "5 5 5! 5 5", 5, 5, others: 4), Course("történelem", "4 5 5! 5", 4, 5, others: 3.7)], missed: 17),
        InventedStudent("average in everything", name: "Kocsis Barnabás", ["matematika", "magyar nyelv", "történelem", "biológia", "angol nyelv", "földrajz"]
            .map { Course($0, "3 4 3! 3 4 2", 3, 3, others: 3.2) }, missed: 35, lates: 2),
    ]
}

@Suite("Recap: invented students")
struct RecapStudentsTests {
    private static let failing = (InventedStudent.all + InventedStudent.random).filter { !$0.recap.failed.isEmpty }
    private func student(_ about: String) throws -> YearRecap { try #require(InventedStudent.all.first { $0.about == about }).recap }

    @Test("whoever failed reads it plainly on the report card, with what was passed beside it, and nowhere that all is well", arguments: failing)
    func failed(_ s: InventedStudent) {
        let r = s.recap, card = RecapCopy.story(.reportCard, r).spoken
        #expect(card.contains("nem sikerült") || card.contains("sem sikerült"), "\(card)")
        let passed = r.reportCard.filter { $0.level ?? 0 >= 2 || $0.shown.hasPrefix("Jól") || $0.shown.hasPrefix("Részt") }.count
        #expect(passed == 0 || card.contains(passed == 1 ? "egy viszont igen" : "\(passed) viszont igen"), "\(card)")
        let end = RecapCopy.story(.summary, r).title
        #expect(!end.contains("Megcsináltad") && !end.contains("Szép év"), "\(end)")
        #expect(![.suspect, .extremes, .finisher, .saver, .middle].contains(r.persona), "no word of a subject to avoid, a sprint, just enough or no drama")
    }

    @Test("no joke about failing: the lines a passing student gets are none of a failing one's", arguments: failing)
    func noJokes(_ s: InventedStudent) {
        var fine = s.recap
        fine.reportCard = fine.reportCard.map { var f = $0; if f.level == nil || f.level == 1 { (f.level, f.shown) = (2, "2") }; return f }
        #expect(Set(RecapCopy.variants(.reportCard, s.recap)).isDisjoint(with: RecapCopy.variants(.reportCard, fine)))
        for page in [RecapPage.nemesis, .comeback] {
            guard let low = page == .nemesis ? fine.nemesis?.subject : fine.comeback?.subject, s.recap.failed.contains(where: { $0.subject == low }) else { continue }
            if page == .nemesis { fine.nemesis?.average = 2.4 } else { fine.comeback?.from = 2; fine.comeback?.to = 2.4 }
            #expect(Set(RecapCopy.variants(page, s.recap)).isDisjoint(with: RecapCopy.variants(page, fine)), "\(page)")
        }
    }

    @Test("an average under 2 is no joke either, and the pass that came of it is told")
    func passedAllTheSame() throws {
        let r = try student("average under 2, passed all the same")
        let lines = RecapCopy.variants(.nemesis, r)
        #expect(r.nemesis?.subject.raw == "matematika" && r.nemesis!.average < 2 && lines.allSatisfy { $0.contains("kettes") }, "\(lines)")
    }

    @Test("a guessing game or a comparison of nothing but 1s is left out")
    func onlyOnes() throws {
        let r = try student("fails everything")
        #expect(r.modes == [1] && r.pages.allSatisfy { ![.guess, .pressure, .top, .duel].contains($0) }, "\(r.pages)")
        var two = r
        two.pressure = .init(big: 1.4, small: 2)
        #expect(two.pages.contains(.pressure))
    }

    @Test("never better than the class: no page of it; once better, there is")
    func duel() throws {
        let r = try student("behind the class in every subject, nothing failed")
        #expect(r.duel?.won == 0 && !r.pages.contains(.duel))
        #expect(try student("not one 5 all year").pages.contains(.duel))
    }

    @Test("no failed average among the best subjects", arguments: InventedStudent.all + InventedStudent.random)
    func top(_ s: InventedStudent) { #expect(s.recap.top.allSatisfy { $0.average >= 2 }) }

    /// Subjects with nothing but words at the end, `short`: KRÉTA's abbreviation beside them.
    private func worded(_ words: [(String, short: String?)]) -> YearRecap {
        var s = InventedStudent("", words.enumerated().map { .init("tárgy\($0.offset)", "4 4", words: $0.element.0) }).data
        for i in s.grades.indices where s.grades[i].kind == .yearEnd { s.grades[i].shortText = words.first { $0.0 == s.grades[i].text }?.short }
        return YearRecap.make(s, visible: s.grades)!
    }

    @Test("results in words: every subject failed only when all of them say so, and an abbreviation hides no failure")
    func words() {
        let says = { (r: YearRecap) in RecapCopy.story(.reportCard, r).spoken }
        #expect(says(worded([("Nem felelt meg", nil), ("Jól megfelelt", nil)])).contains("Egy tárgy nem sikerült, egy viszont igen."))
        #expect(says(worded([("Nem felelt meg", nil), ("Nem osztályozható", nil)])).contains("Idén egyik tárgy sem sikerült."))
        // an exemption is neither
        let exempt = says(worded([("Nem felelt meg", nil), ("Felmentett", nil)]))
        #expect(exempt.contains("Egy tárgy nem sikerült.") && !exempt.contains("egyik tárgy sem") && !exempt.contains("viszont"), "\(exempt)")
        let short = worded([("Nem felelt meg", short: "Nmf."), ("Jól megfelelt", short: "Jól")])
        #expect(short.failed.count == 1 && says(short).contains("egy viszont igen"), "\(says(short))")
        // the school act's own words for a 2 in the first grades
        let lawful = says(worded([("Nem osztályozható", nil), ("Megfelelően teljesített", nil), ("Jól teljesített", nil)]))
        #expect(lawful.contains("2 viszont igen"), "\(lawful)")
        // KRÉTA's dash for an abbreviation says nothing: its words do
        let dash = worded([("Nem felelt meg", short: "-"), ("Jól megfelelt", short: "–")])
        #expect(dash.reportCard.map(\.shown) == ["Nem felelt meg", "Jól megfelelt"])
        // a subject still without its final grade may yet be passed
        let waiting = InventedStudent("", [.init("matematika", "1 1 2", nil, 1), .init("rajz", "4 5 4")])
        #expect(waiting.recap.unfinished)
        let told = waiting.told.map(\.text).joined(separator: " ").replacingOccurrences(of: "**", with: "")
        #expect(told.contains("Egy tárgy nem sikerült.") && !told.contains("egyik tárgy sem"), "\(told)")
        // so is one with only a half-year grade, or with words all year
        let half = InventedStudent("", [.init("matematika", "1 1 2", nil, 1), .init("rajz", "", 5)])
        var evaluated = InventedStudent("", [.init("matematika", "1 1 2", nil, 1), .init("rajz", "5 5")])
        for i in evaluated.data.grades.indices where evaluated.data.grades[i].subject.raw == "rajz" {
            (evaluated.data.grades[i].value, evaluated.data.grades[i].number, evaluated.data.grades[i].text) = (.text, nil, "Ügyes vagy")
        }
        for s in [half, evaluated] { #expect(s.recap.unfinished && !says(s.recap).contains("egyik tárgy sem"), "\(says(s.recap))") }
        let fives = ["matematika", "kémia", "fizika"].map { InventedStudent.Course($0, "5 5", 5, 5) }
        #expect(InventedStudent("", fives).recap.persona == .machine && InventedStudent("", fives + [.init("rajz", "", 5)]).recap.persona != .machine)
        #expect(InventedStudent("", fives + [.init("Magatartás", "", 5)]).recap.persona == .machine, "conduct is no subject to wait for")
    }

    @Test("a first-grader's evaluations in words, or marks without a weight, are not a year without any")
    func uncounted() throws {
        var s = InventedStudent("", [.init("matematika", "4 5 5", words: "Jól megfelelt"), .init("rajz", "5 5", words: "Kiválóan megfelelt")]).data
        for i in s.grades.indices where s.grades[i].isMidYear { (s.grades[i].value, s.grades[i].number, s.grades[i].text) = (.text, nil, "Jól megfelelt") }
        let words = RecapCopy.story(.numbers, try #require(YearRecap.make(s, visible: s.grades))).spoken
        #expect(words.contains("Idén 5 értékelést kaptál.") && !words.contains("egyetlen") && !words.contains("Tiszta lappal"), "\(words)")
        let bare = RecapCopy.story(.numbers, InventedStudent("", [.init("rajz", "5 5 1", nil, 4)], weight: nil).recap).spoken
        #expect(bare.contains("Idén 3 értékelést kaptál.") && !bare.contains("Se ötös, se egyes"), "\(bare)")
        // a weightless mark is the average where there is nothing else, and the last page shows it
        let r = InventedStudent("", [.init("rajz", "5", words: "Jól megfelelt")], weight: nil).recap
        #expect(r.average == 5 && !RecapCopy.variants(.numbers, r).contains { $0.contains("Átlag nem jött ki") }, "\(RecapCopy.variants(.numbers, r))")
        let none = RecapCopy.story(.numbers, InventedStudent("", [.init("rajz", "", nil, 4)]).recap).spoken
        #expect(none.contains("Idén egyetlen évközi jegyet sem kaptál."), "\(none)")
    }

    @Test("the first page speaks of no grades to someone the next page tells had none")
    func introWithoutGrades() {
        let intro = { (grades: String) in RecapCopy.story(.intro, InventedStudent("", [.init("rajz", grades, nil, 4)]).recap).spoken }
        #expect(intro("").contains("Volt benne jó nap és rossz nap is.") && !intro("").contains("jegy"), "\(intro(""))")
        #expect(intro("4 5").contains("Volt benne jó nap, rossz nap és néhány jegy is."))
    }

    @Test("a subject not assessed at the year's end is no best subject, however good its average")
    func failedBest() throws {
        let r = InventedStudent("", [.init("fizika", "5 5 5", words: "Nem osztályozható"), .init("matematika", "4 4", nil, 4), .init("rajz", "4 5", nil, 4),
                                     .init("kémia", "3 4", nil, 3)]).recap
        #expect(r.top.map(\.subject.raw) == ["rajz", "matematika", "kémia"])
        #expect(RecapCopy.story(.summary, r).spoken.contains("rajz") || RecapCopy.story(.summary, r).spoken.contains("Rajz"))
        #expect(RecapShare.content(.summary, of: r, grades: true).best == "Rajz")
        #expect(worded([("Nem  osztályozható", nil), ("Jól\u{A0}megfelelt", nil), ("Nem\u{A0}felelt meg", short: "Nmf.")]).failed.count == 2, "however it is spaced")
    }

    @Test("conduct that couldn't be assessed is no failed subject")
    func conductNotAssessed() {
        let r = InventedStudent("", [.init("matematika", "4 4", 4, 4), .init("Magatartás", "", words: "Nem értékelhető")]).recap
        #expect(r.failed.isEmpty && r.passed.count == 1)
        #expect(!RecapCopy.story(.summary, r).spoken.contains("sikerült"), "\(RecapCopy.story(.summary, r).spoken)")
    }

    @Test("conduct and diligence are not among the subjects counted on the pictures")
    func countedSubjects() {
        let r = InventedStudent("", [.init("etika", "", words: "Jól megfelelt"), .init("Magatartás", "", words: "Példás"), .init("Szorgalom", "", words: "Jó")]).recap
        for (picture, grades) in [(RecapShare.Picture.persona, true), (.summary, true), (.summary, false)] {
            #expect(RecapShare.content(picture, of: r, grades: grades).facts == [.init(value: 1, label: "tantárgy")], "\(picture)")
        }
    }

    @Test("VoiceOver hears what the charts show: the other best subjects, every difference from the class, the week's fives, the answer's bars")
    func charts() throws {
        let fine = try student("fails one subject, the rest is fine")
        #expect(RecapCopy.pictured(.top, fine) == "Ezekben is erős voltál: Angol nyelv 4,71, Digitális kultúra 4,67, Irodalom 4,20, Magyar nyelv 4,00.")
        let duel = RecapCopy.pictured(.duel, fine)
        #expect(duel.hasPrefix("Az osztályátlaghoz képest: Angol nyelv plusz 1,01, ") && duel.hasSuffix("Matematika mínusz 1,85."), "\(duel)")
        #expect(RecapCopy.pictured(.guess, fine) == "Egyes: 6, kettes: 3, hármas: 3, négyes: 13, ötös: 11.")
        #expect(RecapCopy.pictured(.rhythm, .sample) == "Ötösök naponként: hétfő 9, kedd 12, szerda 11, csütörtök 17, péntek 9.")
        #expect(RecapCopy.pictured(.nemesis, fine).isEmpty && RecapCopy.pictured(.missed, fine).isEmpty)
    }

    @Test("a year of the same average everywhere has no lowest one")
    func noLowest() throws {
        #expect(try student("all 5s with conduct and diligence").nemesis == nil && student("average in everything").nemesis == nil)
        #expect(try student("good, one weak spot").nemesis?.subject.raw == "kémia")
    }

    @Test("all 5s are all 5s with conduct and diligence in words beside them")
    func conduct() throws {
        let r = try student("all 5s with conduct and diligence")
        #expect(r.allFives && r.persona == .machine && RecapCopy.variants(.reportCard, r).contains { $0.contains("Csupa ötös") })
    }

    @Test("praise is for what is true of it: strong, quality, could teach it", arguments: InventedStudent.all + InventedStudent.random)
    func praise(_ s: InventedStudent) {
        let r = s.recap, all = s.told.map(\.text).joined(separator: " ")
        if all.contains("igazán erős") { #expect(r.pressure!.small >= 3.5) }
        if all.contains("A minőségre mentél") { #expect(r.average! >= 3) }
        if all.contains("taníthatnál") { #expect(r.top[0].average >= 4) }
    }

    @Test("teaching a subject takes a good average in it, however bad the other")
    func extremes() {
        var r = YearRecap.sample
        (r.missed, r.comeback, r.pressure, r.duel, r.streak) = (.init(lessons: 9), nil, nil, nil, nil)
        (r.reportAverage, r.average) = (3, 3)
        for (best, fits) in [(3.4, false), (4.2, true)] {
            r.top = [best, best].map { .init(subject: Subject(id: "a", raw: "a"), average: $0, fives: 0) }
            r.nemesis?.average = best - 2.1
            #expect((r.persona == .extremes) == fits, "\(best)")
        }
    }

    @Test("a year that fell from the half-year on wasn't without a drama, and the fall is no joke")
    func fell() throws {
        let r = try student("worse all year")
        #expect(r.persona == .survivor, "\(r.persona)")
        let lines = RecapCopy.variants(.reportCard, r)
        #expect(lines.contains { $0.contains("lefelé") } && !lines.contains { $0.contains("másra kellett") }, "\(lines)")
    }

    @Test("a title before the name isn't the family name")
    func titled() throws {
        #expect(try student("all 5s with conduct and diligence").firstName == "Anna")
    }

    @Test("strong in these too: only over a list where all of them are")
    func topHeading() {
        let heading = { (averages: [Double]) in RecapTopPage.heading(averages.map { .init(subject: Subject(id: "a", raw: "a"), average: $0, fives: 0) }) }
        #expect(heading([4.8, 4, 3.5]) == "Ezekben is erős voltál")
        #expect(heading([4.8, 4, 2.4]) == "Utána ezek jöttek" && heading([3.2, 3, 2.9]) == "Utána ezek jöttek")
    }
}

extension Global {
    /// The store reads the keychain and UserDefaults.
    @Suite("Recap while open") @MainActor final class RecapOpen {
        private let saved = SavedAppState()
        @Observable final class Shown { var recap: YearRecap? }
        struct Screen: View {
            @Bindable var shown: Shown
            var body: some View { Color.clear.recapCover($shown.recap) }
        }

        @Test("a final grade corrected or deleted while the recap is open: it tells and shares the new one, or closes when there is none left")
        func corrected() async throws {
            let s = InventedStudent("", [.init("matematika", "1 2 2", 2, 1), .init("rajz", "4 5", 4, 4)]).data
            let store = AppStore(), shown = Shown()
            store.data = s
            shown.recap = YearRecap.make(s, visible: s.grades)
            let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene), window = UIWindow(windowScene: scene)
            window.rootViewController = UIHostingController(rootView: Screen(shown: shown).environment(store))
            window.makeKeyAndVisible()
            defer { window.isHidden = true }
            await until(3) { window.rootViewController?.presentedViewController != nil }
            #expect(shown.recap?.failed.count == 1)

            let final = try #require(s.grades.firstIndex { $0.kind == .yearEnd && $0.subject.raw == "matematika" })
            store.data.grades[final].number = 2
            await until(3) { shown.recap?.failed.isEmpty == true }
            #expect(shown.recap?.reportCard.first?.shown == "2")

            store.data.grades.removeAll { $0.kind == .yearEnd }
            await until(3) { shown.recap == nil }
            #expect(shown.recap == nil)
        }
    }
}
