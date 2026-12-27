import Foundation
import Testing
@testable import Firka

private extension Dice {
    mutating func average(_ from: Int = 100, _ to: Int = 500) -> Double { Double(roll(from...to)) / 100 }
}

private let longest = "mozgóképkultúra és médiaismeret"
private let subjects = ["testnevelés", "matematika", "fizika", "kémia", "biológia-egészségtan", "történelem", "magyar nyelv és irodalom", "magyar nyelv",
                        "angol nyelv", "földrajz", "digitális kultúra", "vizuális kultúra", "ének-zene", longest]

private func subject(_ raw: String) -> Subject { Subject(id: raw, raw: raw) }

/// Any year the counting can give, the odd ones too: nothing at all, a missing part, zeros.
private func student(_ seed: Int) -> YearRecap {
    var d = Dice(state: UInt64(seed) &* 0x9E3779B97F4A7C15)
    var r = YearRecap.sample
    let size = [0, 2, 12, 35, 70][d.roll(0...4)]
    r.counts = (0..<5).map { _ in d.roll(0...size) }
    r.gradeCount = r.counts.reduce(0, +)
    (r.homeworkCount, r.testCount) = (d.roll(0...1) * d.roll(0...200), d.roll(0...1) * d.roll(0...60))
    r.average = r.gradeCount == 0 ? nil : d.average()
    let scores = (0..<d.roll(0...8)).map { _ in YearRecap.Score(subject: subject(subjects[d.roll(0...13)]), average: d.average(), fives: d.roll(0...20)) }
        .sorted { $0.average > $1.average }
    r.top = Array(scores.prefix(5))
    r.nemesis = scores.count >= 3 ? scores.last : nil
    let from = budapest(2026, 11, 3)
    r.streak = d.roll(0...3) == 0 ? nil : .init(length: d.roll(3...16), from: from, to: from.adding(days: d.roll(0...20)))
    let low = d.average(100, 460), high = d.average(Int((low * 100).rounded()) + 30, 500)
    r.comeback = d.roll(0...2) == 0 ? nil : .init(subject: subject(subjects[d.roll(0...13)]), from: low, to: high, line: [low, high])
    let fives = d.roll(1...max(1, r.counts[4]))
    r.rhythm = r.counts[4] < 10 ? nil : .init(weekday: d.roll(1...7), weekdayFives: fives,
                                             month: budapest(2026, 9 + d.roll(0...9), 1), monthGrades: d.roll(3...40))
    r.pressure = d.roll(0...3) == 0 ? nil : .init(big: d.average(), small: d.average())
    r.duel = d.roll(0...3) == 0 ? nil : .init(won: d.roll(0...8), lost: d.roll(0...8), best: subject(longest), lead: d.average(0, 150))
    if r.duel?.won == 0 { r.duel?.lead = -0.2 }
    let lates = d.roll(0...1) * d.roll(0...20)
    r.missed = .init(lessons: d.roll(0...2) * d.roll(0...120), unexcused: 0, lates: lates, lateMinutes: lates * d.roll(0...12))
    r.reportCard = (0..<d.roll(1...12)).map { _ in
        let level = d.roll(0...9) == 0 ? nil : d.roll(1...5)
        return .init(subject: subject(longest), shown: level.map(String.init) ?? "Jól megfelelt", level: level, half: d.roll(0...3) == 0 ? nil : d.roll(1...5))
    }
    let levels = r.reportCard.compactMap(\.level)
    r.reportAverage = levels.isEmpty ? nil : Double(levels.reduce(0, +)) / Double(levels.count)
    return r
}

private let students = (1...1500).map(student)

/// A year without anything special: the last personality.
private let plain: YearRecap = {
    var r = YearRecap.sample
    (r.gradeCount, r.counts, r.average) = (80, [5, 10, 25, 15, 25], 3.6)
    r.top = [(4.4, 0), (4.2, 1), (3.9, 2)].map { .init(subject: subject(subjects[$0.1]), average: $0.0, fives: 4) }
    r.nemesis = .init(subject: subject("kémia"), average: 2.9, fives: 1)
    r.streak = .init(length: 4, from: budapest(2026, 11, 3), to: budapest(2026, 11, 9))
    r.comeback = nil
    r.rhythm = .init(weekday: 4, weekdayFives: 6, month: budapest(2026, 11, 1), monthGrades: 14)
    r.pressure = .init(big: 3.5, small: 3.6)
    r.duel = .init(won: 4, lost: 4, best: subject("matematika"), lead: 0.3)
    r.missed = .init(lessons: 24, unexcused: 0, lates: 2, lateMinutes: 9)
    r.reportCard = [5, 4, 3, 3].map { (n: Int) in .init(subject: subject("fizika"), shown: "\(n)", level: n, half: n) }
    r.reportAverage = 3.75
    return r
}()

private func with(_ change: (inout YearRecap) -> Void) -> YearRecap { var r = plain; change(&r); return r }

private func score(_ average: Double, _ raw: String = "matematika") -> YearRecap.Score { .init(subject: subject(raw), average: average, fives: 6) }

@Suite("Recap: personality and lines")
struct RecapPersonaTests {
    static let ways: [(Persona, YearRecap)] = [
        (.machine, with { $0.reportCard = [5, 5, 5].map { (n: Int) in .init(subject: subject("fizika"), shown: "5", level: n, half: 4) }; $0.reportAverage = 5 }),
        (.furniture, with { $0.missed = .init() }),
        (.ghost, with { $0.missed.lessons = 100 }),
        (.comeback, with { $0.comeback = .init(subject: subject("fizika"), from: 2.3, to: 3.3, line: [2.3, 3.3]) }),
        (.late, with { $0.missed.lateMinutes = 60 }),
        (.terminator, with { $0.pressure = .init(big: 4.3, small: 4) }),
        (.monday, with { $0.rhythm?.weekday = 2; $0.rhythm?.weekdayFives = 10 }),
        (.factory, with { $0.streak?.length = 10 }),
        (.genius, with { $0.top = [score(4.7), score(4.2), score(4)] }),
        (.lifter, with { $0.duel?.won = 5; $0.duel?.lost = 1 }),
        (.suspect, with { $0.reportAverage = 4.5 }),
        (.survivor, with { $0.average = 2.74 }),
        (.extremes, with { $0.top[0].average = 4.9; $0.top[1].average = 4.8; $0.nemesis?.average = 2.9 }),
        (.collector, with { $0.gradeCount = 130 }),
        (.finisher, with { $0.rhythm?.month = budapest(2027, 5, 1) }),
        (.fours, with { $0.counts = [2, 8, 20, 30, 20] }),
        (.saver, with { $0.counts = [2, 8, 30, 20, 20] }),
        (.middle, plain),
    ]

    @Test("every personality can be reached, each by its own rule")
    func reachable() {
        for (persona, r) in Self.ways { #expect(r.persona == persona) }
        #expect(Self.ways.map(\.0) == Persona.allCases && Persona.allCases.count >= 12)
    }

    @Test("just under its limit a personality doesn't show")
    func limits() {
        #expect(with { $0.missed.lessons = 99 }.persona == .middle)
        #expect(with { $0.missed.lateMinutes = 59 }.persona == .middle)
        #expect(with { $0.missed = .init(lessons: 0, unexcused: 0, lates: 1, lateMinutes: 0) }.persona == .middle, "late, minutes unknown")
        #expect(with { $0.comeback = .init(subject: subject("fizika"), from: 2.3, to: 3.29, line: []) }.persona == .middle)
        #expect(with { $0.pressure = .init(big: 3.9, small: 3.2) }.persona == .middle, "better in big tests, but not good")
        #expect(with { $0.streak?.length = 9 }.persona == .middle)
        #expect(with { $0.rhythm?.weekday = 2 }.persona == .middle, "a quarter of the fives is an ordinary Monday")
        #expect(with { $0.counts = [2, 8, 25, 25, 20] }.persona == .middle, "a tie has no king")
        #expect(with { $0.reportCard = [.init(subject: subject("fizika"), shown: "5", level: 5, half: nil)]; $0.reportAverage = 5 }.persona != .machine)
    }

    @Test("only a year that began in the autumn warmed up in September")
    func finisher() {
        let may = with { $0.rhythm?.month = budapest(2027, 5, 1); $0.fullYear = false }
        #expect(may.persona != .finisher)
    }

    @Test("three subjects down since the half-year, one of them made up for elsewhere: no \"just enough\"; as many up as down is no hard year")
    func fell() {
        let year = { (steps: [(Int, Int)]) in
            with { r in
                r.counts = [2, 8, 30, 20, 20]
                r.reportCard = steps.enumerated().map { i, s in .init(subject: subject("t\(i)"), shown: "\(s.1)", level: s.1, half: s.0) }
            }
        }
        #expect(year([(4, 3), (4, 3), (4, 3), (2, 3)]).persona == .survivor)
        #expect(year([(4, 3), (4, 3), (4, 3), (2, 3), (2, 3)]).persona == .saver)
        #expect(year([(4, 3), (4, 3), (3, 3)]).persona == .saver)
    }

    @Test("a text beside the fives: not all fives")
    func textBesideFives() {
        let mixed = with { r in
            r.reportCard = [5, 5, nil].map { .init(subject: subject("fizika"), shown: "", level: $0, half: nil) }
            r.reportAverage = 5
        }
        #expect(!RecapCopy.variants(.reportCard, mixed).contains { $0.contains("Csupa ötös") || $0.contains("számjeggyel") })
    }

    @Test("a year with nothing in it still has a personality and a line for every page")
    func empty() {
        let r = YearRecap(firstName: "", schoolYear: "2026/27", gradeCount: 0, counts: [0, 0, 0, 0, 0], homeworkCount: 0, testCount: 0, top: [],
                          missed: .init(lessons: 3), reportCard: [])
        #expect(r.persona == .middle)
        for page in RecapPage.allCases { #expect(!RecapCopy.line(page, r).isEmpty) }
        for guess in 1...5 { #expect(!RecapCopy.guessed(guess, r).isEmpty) }
    }

    @Test("each has a name, an emoji and two short sentences of its own")
    func cards() {
        let all = Persona.allCases
        #expect(Set(all.map(\.name)).count == all.count && Set(all.map(\.emoji)).count == all.count && Set(all.map(\.text)).count == all.count)
        for p in all {
            #expect(p.emoji.count == 1 && !p.name.isEmpty && p.name.count <= 24)
            #expect(p.text.count <= 120 && p.text.filter { ".?!".contains($0) }.count == 2, "\(p.text)")
        }
    }

    private func check(_ s: String, _ what: String) {
        #expect(!s.isEmpty && s == s.trimmingCharacters(in: .whitespaces) && !s.contains("  "), "\(what): \(s)")
        #expect(s.count <= 90, "\(what), \(s.count): \(s)")
        #expect(s.last.map { ".?!".contains($0) } == true, "\(what): \(s)")
        for bad in ["Ide jön", "nil", "Optional", "\\(", "%@"] { #expect(!s.contains(bad), "\(what): \(s)") }
        #expect(!s.split(whereSeparator: { !$0.isNumber && $0 != "," }).contains("0"), "a zero as a result, \(what): \(s)")
    }

    @Test("every variant of every page and range: filled in, short enough, at least three to choose from")
    func lines() {
        for r in students + Self.ways.map(\.1) + [.sample] {
            for page in RecapPage.allCases {
                let all = RecapCopy.variants(page, r)
                all.forEach { check($0, page.rawValue) }
                let left = switch page {
                case .top: r.top.isEmpty
                case .streak: r.streak == nil
                case .comeback: r.comeback == nil
                case .rhythm: r.rhythm == nil
                case .pressure: r.pressure == nil
                case .duel: r.duel == nil
                case .nemesis: r.nemesis == nil
                default: false
                }
                if !left { #expect(Set(all).count >= 3 && Set(all).count == all.count, "\(page.rawValue): \(all)") }
                #expect(all.contains(RecapCopy.line(page, r)))
            }
            for guess in 1...5 {
                let all = RecapCopy.guessVariants(guess, r)
                all.forEach { check($0, "guess \(guess)") }
                #expect(all.contains(RecapCopy.guessed(guess, r)) && (r.gradeCount == 0 || Set(all).count >= 3))
            }
        }
    }

    @Test("what a page tells: whole sentences for any year, the joke last, and the title for how it went")
    func stories() {
        for r in students + Self.ways.map(\.1) + [.sample] {
            for page in r.pages {
                let s = RecapCopy.story(page, r)
                #expect(s.says.last == RecapCopy.line(page, r))
                for t in [s.title] + s.says {
                    #expect(!t.isEmpty && t.count <= 130 && !t.contains("  ") && ".?!:".contains(t.last!), "\(page.rawValue): \(t)")
                    #expect(t.components(separatedBy: "**").count % 2 == 1, "an open mark, \(page.rawValue): \(t)")
                    for bad in ["nil", "Optional", " 0 ", "**0 "] { #expect(!t.contains(bad), "\(page.rawValue): \(t)") }
                }
                #expect(!s.spoken.contains("*"))
            }
            for guess in 1...5 { #expect(RecapCopy.story(.guess, r, guess: guess).says.last == RecapCopy.guessed(guess, r)) }
        }
        let title = { (page: RecapPage, change: (inout YearRecap) -> Void) in RecapCopy.story(page, with(change)).title }
        #expect(title(.summary) { $0.average = 4.4 } == "Szép év volt, László." && title(.summary) { $0.average = 2.2 }.hasPrefix("Nehéz év volt"))
        #expect(title(.intro) { $0.firstName = "" } == "Szia!")
        #expect(title(.pressure) { $0.pressure = .init(big: 4, small: 4.5) } == "A kis jegyekben vagy igazán erős.")
        #expect(title(.duel) { $0.duel?.lost = 9 } == "Az osztályátlag idén erősebb volt.")
        #expect(title(.nemesis) { $0.nemesis = score(2.1, "angol nyelv") } == "Az angol nyelv nem könnyítette meg a dolgod.")
        #expect(title(.top) { $0.top = [score(2.8)] } == "Idén a matematika ment a legjobban.")
    }

    @Test("absences and lateness are told as KRÉTA knows them")
    func missedStories() {
        let told = { (m: YearRecap.Missed) in RecapStory(title: "", says: RecapCopy.story(.missed, with { $0.missed = m }).says.dropLast()).spoken.trimmingCharacters(in: .whitespaces) }
        #expect(told(.init(lessons: 43, lates: 9, lateMinutes: 74)) == "9 alkalommal késtél, összesen 74 percet.")
        #expect(told(.init(lessons: 5)) == "Összesen 5 óráról maradtál távol. Viszont egyszer sem késtél.")
        #expect(told(.init(lates: 1, lateMinutes: 4)) == "Egyszer késtél, 4 percet.")
        #expect(told(.init(lates: 2, lateMinutes: 7, unknownLates: 1)) == "2 alkalommal késtél, összesen legalább 7 percet.")
        #expect(told(.init(lates: 3)) == "3 alkalommal késtél.", "minutes unknown")
        #expect(told(.init()) == "Se hiányzás, se késés egész évben.")
    }

    @Test("the line fits the result: its ranges don't share a sentence")
    func ranges() {
        func apart(_ page: RecapPage, _ years: [YearRecap]) {
            let sets = years.map { Set(RecapCopy.variants(page, $0)) }
            for i in sets.indices { for j in sets.indices where i < j { #expect(sets[i].isDisjoint(with: sets[j]), "\(page.rawValue) \(i), \(j)") } }
        }
        func card(_ levels: Int?...) -> YearRecap {
            with { r in
                r.reportCard = levels.map { .init(subject: subject("fizika"), shown: "", level: $0, half: nil) }
                let l = levels.compactMap { $0 }
                r.reportAverage = l.isEmpty ? nil : Double(l.reduce(0, +)) / Double(l.count)
            }
        }
        apart(.missed, [0, 5, 40, 120].map { n in with { $0.missed = .init(lessons: n) } } + [with { $0.missed = .init(lessons: 0, lates: 3) }])
        apart(.duel, [(7, 0), (6, 2), (4, 4), (2, 6)].map { d in with { $0.duel?.won = d.0; $0.duel?.lost = d.1 } })
        apart(.pressure, [4.5, 4, 3.2].map { big in with { $0.pressure = .init(big: big, small: 4) } })
        apart(.nemesis, [4.8, 4, 3, 1.9].map { a in with { $0.nemesis = score(a, longest) } })
        apart(.streak, [4, 7, 12].map { n in with { $0.streak?.length = n } })
        apart(.reportCard, [card(5, 5, 5), card(5, 5, 4), card(4, 4, 3), card(3, 3, 2), card(5, 4, 1), card(nil, nil)])
        apart(.numbers, [0, 30, 100, 170].map { n in with { $0.gradeCount = n; $0.homeworkCount = 0; $0.testCount = 0 } })
        apart(.rhythm, (2...7).map { day in with { $0.rhythm?.weekday = day } })
    }

    @Test("a subject's own joke comes by KRÉTA's name for it, and only where it is true")
    func subjectJokes() {
        func nemesis(_ raw: String, _ average: Double = 2.4) -> [String] { RecapCopy.variants(.nemesis, with { $0.nemesis = score(average, raw) }) }
        #expect(nemesis("történelem") != nemesis("matematika") && nemesis("földrajz") != nemesis("vizuális kultúra"))
        #expect(nemesis("magyar nyelv") == nemesis(longest), "grammar is no foreign language")
        #expect(nemesis("matematika", 4.8) == nemesis(longest, 4.8), "a good average has nothing to forgive")
    }

    @Test("the guess: right, near and far, both ways, and a tie at the top")
    func guesses() {
        let fours = with { $0.counts = [1, 5, 10, 40, 20] }, tie = with { $0.counts = [1, 5, 30, 10, 30] }
        let sets = [4, 3, 5, 2].map { Set(RecapCopy.guessVariants($0, fours)) }
        for i in sets.indices { for j in sets.indices where i < j { #expect(sets[i].isDisjoint(with: sets[j])) } }
        #expect(RecapCopy.guessVariants(1, fours) == RecapCopy.guessVariants(2, fours), "both far below")
        #expect(RecapCopy.guessVariants(3, tie) == RecapCopy.guessVariants(5, tie), "either is right")
        #expect(Set(RecapCopy.guessVariants(3, tie)).isDisjoint(with: sets[0]), "but not alone")
        #expect(Set(RecapCopy.guessVariants(4, tie)).isDisjoint(with: RecapCopy.guessVariants(3, tie)))
    }

    @Test("the guess is answered: what was tapped, how many there were of it, and of the most frequent")
    func guessAnswered() {
        let told = { (guess: Int, counts: [Int]) in
            let s = RecapCopy.story(.guess, with { $0.counts = counts }, guess: guess)
            return RecapStory(title: s.title, says: s.says.dropLast()).spoken
        }
        #expect(told(4, [1, 5, 10, 40, 20]) == "Eltaláltad! Tényleg négyesből volt a legtöbb: 40.")
        #expect(told(5, [1, 5, 10, 40, 20]) == "Majdnem! Te ötösre tippeltél, de abból csak 20 volt. Négyesből viszont 40.")
        #expect(told(1, [0, 5, 10, 40, 20]) == "Ezt nem találtad el. Te egyesre tippeltél, de abból egy sem volt. Négyesből viszont 40.")
        #expect(told(3, [1, 5, 30, 10, 30]) == "Eltaláltad! Igaz, holtverseny lett: hármasból és ötösből is 30 volt.")
        #expect(told(4, [1, 5, 30, 10, 30]) == "Ezt nem találtad el. Te négyesre tippeltél, de abból csak 10 volt. Hármasból és ötösből viszont 30.")
    }

    @Test("the question and the card don't give the answer away")
    func noSpoilers() {
        for page in [RecapPage.guess, .persona] {
            let all = Set(RecapCopy.variants(page, plain))
            for r in students { #expect(Set(RecapCopy.variants(page, r)) == all) }
        }
    }

    @Test("the same recap always gives the same lines, on every phone")
    func stable() {
        // written down, so that a pick changing between launches or versions shows
        #expect(RecapCopy.pick(["a", "b", "c", "d", "e"], "intro", .sample) == "e")
        #expect(RecapPage.allCases.map { RecapCopy.line($0, .sample) } == RecapPage.allCases.map { RecapCopy.line($0, .sample) })
        var renamed = YearRecap.sample
        renamed.firstName = "Anna"
        #expect(RecapCopy.line(.intro, renamed) == RecapCopy.line(.intro, .sample))
    }

    @Test("different years get different lines: every variant of a range comes up, none of them too often")
    func varied() {
        for page in [RecapPage.intro, .guess, .persona, .summary] {
            let seen = Dictionary(grouping: students.filter { $0.gradeCount > 0 }) { RecapCopy.line(page, $0) }.mapValues(\.count)
            let all = RecapCopy.variants(page, plain).count, fair = seen.values.reduce(0, +) / all
            #expect(seen.count == all && seen.values.allSatisfy { $0 > fair / 2 && $0 < fair * 2 }, "\(page.rawValue): \(seen)")
        }
        #expect(Set(students.map(\.persona)).count >= 10)
    }

    @Test("only drawing is art: a trade's technical drawing isn't")
    func technicalDrawing() {
        let lines = { (raw: String) in
            RecapCopy.variants(.top, with { $0.top = [.init(subject: subject(raw), average: 4.6, fives: 3)] + $0.top.dropFirst() })
        }
        #expect(lines("vizuális kultúra").contains { $0.contains("Művészlélek") } && lines("rajz").contains { $0.contains("Művészlélek") })
        for raw in ["műszaki rajz", "szakrajz", "gépészeti rajz"] { #expect(!lines(raw).contains { $0.contains("Művész") || $0.contains("kiállítás") }, "\(raw)") }
    }
}
