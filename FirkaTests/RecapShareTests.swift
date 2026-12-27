import SwiftUI
import Testing
@testable import Firka

private let longest = "mozgóképkultúra és médiaismeret"

private func subject(_ raw: String) -> Subject { Subject(id: raw, raw: raw) }

/// A year whose every number is one of a kind, so that finding it on a picture tells where it came from.
private let telling: YearRecap = {
    var r = YearRecap.sample
    (r.firstName, r.gradeCount, r.counts, r.homeworkCount, r.testCount) = ("Zsófia", 163, [11, 12, 13, 14, 113], 91, 46)
    r.average = 4.37
    r.nemesis = .init(subject: subject("nemezistan"), average: 1.38, fives: 0)
    r.comeback = .init(subject: subject("fordulattan"), from: 1.73, to: 3.19, line: [1.73, 3.19])
    r.pressure = .init(big: 2.29, small: 3.71)
    r.duel = .init(won: 67, lost: 59, best: subject("párbajtan"), lead: 0.77)
    r.missed = .init(lessons: 437, unexcused: 28, lates: 83, lateMinutes: 1296)
    r.reportCard = [.init(subject: subject("bizonyítványtan"), shown: "2", level: 2, half: 3), .init(subject: subject("énektan"), shown: "Jól megfelelt")]
    r.reportAverage = 2.06
    return r
}()

/// Whether the number stands anywhere in what is drawn, as text or as a value still to be written out.
private func holds(_ c: RecapShare.Content, _ number: Double) -> Bool {
    let all = "\(c)", texts = number == number.rounded() ? ["\(Int(number))"] : [number.hu2, "\(number)"]
    return texts.contains { all.range(of: "(?<![0-9])\(NSRegularExpression.escapedPattern(for: $0))(?![0-9])", options: .regularExpression) != nil }
}

private func thin(_ change: (inout YearRecap) -> Void = { _ in }) -> YearRecap {
    var r = YearRecap(firstName: "", schoolYear: "2026/27", gradeCount: 0, counts: [0, 0, 0, 0, 0], homeworkCount: 0, testCount: 0,
                      average: nil, top: [], reportCard: [.init(subject: subject("etika"), shown: "Kiválóan megfelelt")])
    change(&r)
    return r
}

/// 20 subjects with the longest name there is, the first few with a text grade.
private let crowded: YearRecap = {
    var r = YearRecap.sample
    r.firstName = "Maximilián-Krisztofer"
    r.reportCard = (0..<20).map { .init(subject: Subject(id: "c\($0)", raw: longest), shown: $0 < 3 ? "Kiválóan megfelelt" : "4", level: $0 < 3 ? nil : 4, half: 3) }
    r.top = (0..<5).map { .init(subject: Subject(id: "c\($0)", raw: longest), average: 4.86, fives: 104) }
    (r.gradeCount, r.homeworkCount, r.testCount) = (1204, 1187, 142)
    r.duel?.rows = (0..<20).map { .init(subject: Subject(id: "c\($0)", raw: longest), lead: Double($0 - 6) / 10) }
    r.missed.lessons = 640
    return r
}()

/// The recap's last three pages and its pictures.
@Suite("Recap share")
@MainActor
struct RecapShareTests {
    @Test("no picture tells of absences, the class average, the duel, or a weakness, whatever the switch", arguments: RecapShare.Picture.allCases, [false, true])
    func forbidden(_ picture: RecapShare.Picture, _ grades: Bool) {
        let c = RecapShare.content(picture, of: telling, grades: grades)
        for n in [437, 28, 83, 1296, 67, 59, 0.77, 1.38, 1.73, 3.19, 2.29, 3.71] { #expect(!holds(c, Double(n)), "\(n)") }
        for word in ["nemezistan", "fordulattan", "párbajtan", "osztályátlag"] { #expect(!"\(c)".lowercased().contains(word), "\(word)") }
        #expect(c.firstName == "Zsófia" && c.schoolYear == "2026/27")
    }

    @Test("the final grades and the overall average wait for the switch, and are on the summary alone")
    func grades() {
        for picture in RecapShare.Picture.allCases {
            for on in [false, true] {
                let c = RecapShare.content(picture, of: telling, grades: on), shows = on && picture == .summary
                #expect(holds(c, 4.37) == shows && holds(c, 2.06) == shows, "\(picture) \(on)")
                #expect("\(c)".lowercased().contains("bizonyítványtan") == shows && "\(c)".contains("Jól megfelelt") == shows, "\(picture) \(on)")
            }
        }
        #expect(RecapShare.content(.summary, of: telling, grades: true).rows == [
            .init(subject: "Bizonyítványtan", shown: "2", level: 2), .init(subject: "Énektan", shown: "Jól megfelelt")])
    }

    @Test("the summary: the personality, the best subject by name only, and the year's numbers")
    func summary() {
        let c = RecapShare.content(.summary, of: telling, grades: false)
        #expect(c.persona == telling.persona.name && c.emoji == telling.persona.emoji && c.personaText == nil)
        #expect(c.best == "Digitális kultúra" && !holds(c, 4.86))
        #expect(c.facts.map(\.value) == [163, 113, 91] && c.streak == 9 && c.week == .init(best: 5, fives: [9, 12, 11, 17, 9, 0, 0]))
        #expect(c.counts.isEmpty, "how many ones and twos: only with the switch")
        let whole = RecapShare.content(.summary, of: telling, grades: true)
        #expect(whole.facts.map(\.value) == [163, 4.37, 9, 91] && whole.counts == [11, 12, 13, 14, 113])
    }

    @Test("the personality's picture has the year's good numbers and the best subject too")
    func persona() {
        let c = RecapShare.content(.persona, of: telling, grades: true)
        #expect(c.facts.map(\.value) == [163, 113, 9] && c.best == "Digitális kultúra" && c.bestEmoji == "💻" && c.counts.isEmpty)
    }

    @Test("the top five: names, averages and fives, best first")
    func top() {
        let c = RecapShare.content(.top, of: telling, grades: false)
        #expect(c.rows.map(\.shown) == ["4,86", "4,80", "4,62", "4,31", "4,18"])
        #expect(c.rows.first == .init(subject: "Digitális kultúra", shown: "4,86", note: "12 ötös", emoji: "💻", value: 4.86) && c.persona == nil && c.facts.isEmpty)
    }

    @Test("a personality's text that speaks of absences or of the class average stays off the picture; the others are on it")
    func personaTexts() {
        for p in Persona.allCases {
            let shared = RecapShare.text(p)
            #expect((shared == nil) == [.furniture, .ghost, .late, .lifter].contains(p), "\(p)")
            if let shared { #expect(!["osztály", "hiányz", "késés", "itt vagy, hol nem"].contains { shared.lowercased().contains($0) }, "\(p)") }
        }
    }

    @Test("a real snapshot: neither the family name, nor the school, nor a teacher, nor an excuse", arguments: RecapShare.Picture.allCases, [false, true])
    func snapshot(_ picture: RecapShare.Picture, _ grades: Bool) throws {
        var s = Snapshot.yearEndDemo
        (s.studentName, s.schoolName) = ("Titkosi Zsófia Borbála", "Rejtély Gimnázium")
        for i in s.grades.indices { s.grades[i].teacher = "Tanár Tamara" }
        for i in s.homework.indices { s.homework[i].teacher = "Tanár Tamara" }
        for i in s.tests.indices { s.tests[i].teacher = "Tanár Tamara" }
        for i in s.absences.indices { (s.absences[i].excuse, s.absences[i].recordedBy) = ("Orvosi igazolás", "Tanár Tamara") }
        s.loadedKinds = ["grades", "absences", "homework", "tests"]
        // a teacher's own words in place of a grade, and an exemption, which is nobody's business
        let final = try #require(s.grades.lastIndex { $0.kind == .yearEnd })
        for text in ["Felmentett", "Tanár Tamara szerint rengeteget fejlődött, Zsófia pedig sokat hiányzott."] {
            (s.grades[final].value, s.grades[final].number, s.grades[final].text, s.grades[final].shortText) = (.text, nil, text, nil)
            let recap = try #require(YearRecap.make(s, visible: s.grades))
            let c = RecapShare.content(picture, of: recap, grades: grades), all = "\(c)"
            for word in ["Titkosi", "Borbála", "Rejtély", "Tamara", "Orvosi", "hiányz", "Felmentett"] { #expect(!all.contains(word), "\(word)") }
            #expect(c.firstName == "Zsófia")
            if grades, picture == .summary { #expect(c.rows.count == recap.reportCard.count && c.rows.contains { $0.shown == "szöveges" }) }
        }
    }

    @Test("which pictures are offered: the top subjects only when the story had them")
    func offered() {
        #expect(RecapShare.pictures(.sample) == [.summary, .persona, .top], "the whole year first")
        #expect(RecapShare.pictures(thin()) == [.summary, .persona])
        #expect(RecapShare.pictures(thin { $0.top = Array(YearRecap.sample.top.prefix(1)) }) == [.summary, .persona])
    }

    @Test("thin data: no empty number, no made-up zero, and still something to show")
    func thinData() {
        for grades in [false, true] {
            let c = RecapShare.content(.summary, of: thin(), grades: grades)
            #expect(c.best == nil && c.reportAverage == nil && c.facts == [.init(value: 1, label: "tantárgy")])
            #expect(c.rows.map(\.shown) == (grades ? ["Kiválóan megfelelt"] : []))
        }
    }

    @Test("a picture is 1080 × 1920 and not blank, with thin data and with 20 long subjects too", arguments: RecapShare.Picture.allCases, [false, true])
    func size(_ picture: RecapShare.Picture, _ grades: Bool) throws {
        for (name, r) in [("sample", .sample), ("thin", thin()), ("crowded", crowded)] {
            let image = try #require(RecapShare.image(RecapShare.content(picture, of: r, grades: grades))), cg = try #require(image.cgImage)
            #expect(cg.width == 1080 && cg.height == 1920 && image.scale == 1, "\(name)")
            #expect(try Self.whites(cg) > 2000, "\(name): only the background")
        }
    }

    @Test("everything on a picture has its room: 20 subjects with the longest name, the longest first name")
    func pictureFits() throws {
        for r in [YearRecap.sample, crowded, thin()] {
            for picture in RecapShare.Picture.allCases {
                for grades in [false, true] {
                    // without the picture's height: what its content would take by itself
                    let renderer = ImageRenderer(content: RecapFinalePicture(content: RecapShare.content(picture, of: r, grades: grades)).frame(width: 360))
                    renderer.proposedSize = ProposedViewSize(width: 360, height: nil)
                    let image = try #require(renderer.uiImage)
                    #expect(image.size.height <= 640 && image.size.width <= 360, "\(picture) \(grades): \(image.size)")
                }
            }
        }
    }

    @Test("the subjects' names keep a readable size: the picture's rows aren't squeezed")
    func readableNames() throws {
        // a name alone at its size against the same rows with no name: the difference is the ink of the names
        var c = RecapShare.content(.top, of: .sample, grades: false)
        let named = try Self.whites(#require(RecapShare.image(c)?.cgImage))
        for i in c.rows.indices { c.rows[i].subject = " " }
        #expect(try named - Self.whites(#require(RecapShare.image(c)?.cgImage)) > 12_000)
    }

    /// Real ones, the kind a technikum's report card is full of.
    private static let longNames = ["Ipari robotok alkalmazásának alapjai", "Anyag- és gyártásismeret", "Informatikai és távközlési alapok I", "A vendégtéri értékesítés alapjai"]

    /// The names whose end isn't drawn: with another last letter the picture stays the same.
    private func cut(_ names: [String], _ draw: ([String]) throws -> CGImage) throws -> [String] {
        let whole = try ink(draw(names))
        return try names.indices.filter { i in
            var other = names
            other[i] = String(names[i].dropLast()) + "w"
            return try ink(draw(other)) == whole
        }.map { names[$0] }
    }

    private func ink(_ cg: CGImage) throws -> Data { try #require(cg.dataProvider?.data) as Data }

    /// `height`: with a large text more than any phone's, as what scrolls isn't drawn.
    private func drawn(_ page: RecapPage, _ r: YearRecap, size: DynamicTypeSize = .large, height: Double = 520) throws -> CGImage {
        let renderer = ImageRenderer(content: RecapPageView(page: page, recap: r, motion: .still, answered: {}, again: {}).environment(\.dynamicTypeSize, size).environment(\.colorScheme, .dark))
        renderer.proposedSize = ProposedViewSize(width: 375, height: height)
        renderer.scale = 2  // set, it draws again: a ScaledMetric is still unscaled in the first pass
        return try #require(renderer.uiImage?.cgImage)
    }

    @Test("a long subject's name is there to its end: on the class average's page of 20 subjects, the best subjects' picture, the summary's of 20")
    func wholeNames() throws {
        #expect(try cut(Self.longNames) { names in
            var r = YearRecap.sample
            r.duel?.rows = (0..<20).map { .init(subject: subject(names[$0 % names.count]), lead: $0 < names.count ? 1 - Double($0) / 10 : 0.1) }
            return try drawn(.duel, r)
        } == [], "duel")
        for first in Self.longNames {
            #expect(try cut([first]) { names in
                var c = RecapShare.content(.top, of: .sample, grades: false)
                c.rows[0].subject = names[0]
                return try #require(RecapShare.image(c)?.cgImage)
            } == [], "top")
        }
        #expect(try cut(Self.longNames) { names in
            var c = RecapShare.content(.summary, of: crowded, grades: true)
            for i in names.indices { c.rows[i + 3].subject = names[i] }
            return try #require(RecapShare.image(c)?.cgImage)
        } == [], "summary")
    }

    @Test("a page's title is there to its end with a long subject in it, at every text size", arguments: [DynamicTypeSize.large, .xxxLarge, .accessibility1, .accessibility5],
          ["Informatikai és távközlési alapok I.", "Asztali és mobil alkalmazások fejlesztése és tesztelése"])
    func wholeTitles(_ size: DynamicTypeSize, _ raw: String) throws {
        var r = YearRecap.sample
        r.nemesis?.subject = subject(raw)
        #expect(try cut([RecapCopy.story(.nemesis, r).title]) { titles in
            let page = RecapTold(story: .init(title: titles[0], says: []), on: true) { EmptyView() }.foregroundStyle(.white)
            let renderer = ImageRenderer(content: page.environment(\.dynamicTypeSize, size).environment(\.colorScheme, .dark))
            renderer.proposedSize = ProposedViewSize(width: 375, height: 1500)
            return try #require(renderer.uiImage?.cgImage)
        } == [])
    }

    @Test("with a large text the names on the class average's page and the best subject on the last one are there to their end too",
          arguments: [DynamicTypeSize.large, .xLarge, .xxxLarge, .accessibility2, .accessibility4])
    func wholeNamesLarge(_ size: DynamicTypeSize) throws {
        let short = try cut(Self.longNames) { names in
            var r = YearRecap.sample
            r.duel?.rows = names.enumerated().map { .init(subject: subject($1), lead: 1 - Double($0) / 10) }
            return try drawn(.duel, r, size: size, height: 2400)
        }
        #expect(short.isEmpty, "duel: \(short)")
        for name in Self.longNames {
            #expect(try cut([name]) { names in
                var r = YearRecap.sample
                r.top[0].subject = subject(names[0])
                return try drawn(.summary, r, size: size, height: 2400)
            } == [], "summary")
        }
    }

    @Test("the personality's name on the last page keeps its size beside a best subject of several lines", arguments: [DynamicTypeSize.large, .xxxLarge, .accessibility4])
    func personaBesideBest(_ size: DynamicTypeSize) throws {
        let ink = { (best: String) in
            let drawn = { (persona: String) in
                var c = RecapShare.content(.summary, of: .sample, grades: true)
                (c.persona, c.best, c.rows) = (persona, best, [])
                let renderer = ImageRenderer(content: RecapFinaleBoard(content: c).foregroundStyle(.white).background(.black).environment(\.dynamicTypeSize, size).environment(\.colorScheme, .dark))
                renderer.proposedSize = ProposedViewSize(width: 291, height: nil)
                return try Self.whites(#require(renderer.uiImage?.cgImage))
            }
            return try drawn("Négyeskirály") - drawn(" ")
        }
        let long = try ink(Self.longNames[0]), short = try ink("Rajz")
        #expect(Double(long) > Double(short) * 0.8, "\(long) of \(short)")
    }

    @Test("the personality and the figures grow with the text size, not only the words beside them")
    func figuresGrow() throws {
        let height = { (c: RecapShare.Content, small: Bool, size: DynamicTypeSize) in
            let renderer = ImageRenderer(content: RecapFinaleBoard(content: c).environment(\.recapSmall, small).environment(\.dynamicTypeSize, size))
            renderer.proposedSize = ProposedViewSize(width: 330, height: nil)
            return try #require(renderer.uiImage).size.height
        }
        let named = RecapShare.Content(picture: .summary, firstName: "", schoolYear: "", persona: "Őr")
        let figure = RecapShare.Content(picture: .summary, firstName: "", schoolYear: "", facts: [.init(value: 166, label: ""), .init(value: 4, label: "")])
        for (c, small) in [(named, true), (named, false), (figure, true), (figure, false)] {
            let empty = RecapShare.Content(picture: .summary, firstName: "", schoolYear: "")
            #expect(try height(c, small, .accessibility3) - height(empty, small, .accessibility3) > (height(c, small, .large) - height(empty, small, .large)) * 1.7, "\(c.persona ?? "166") \(small)")
        }
    }

    @Test("a button's word stays in one line, whatever the text size", arguments: [DynamicTypeSize.large, .xxxLarge, .accessibility1, .accessibility4])
    func buttons(_ size: DynamicTypeSize) throws {
        let height = { (title: String) in
            let renderer = ImageRenderer(content: RecapFinaleCapsule(title: title, symbol: "square.and.arrow.up").environment(\.dynamicTypeSize, size))
            renderer.proposedSize = ProposedViewSize(width: 158, height: nil)  // half of the smallest phone's
            return try #require(renderer.uiImage).size.height
        }
        #expect(try height("Megosztás") == height("Új"))
    }

    @Test("with the largest text the number's sentences don't wait for it to stop: it is under them, off the screen")
    func numbersLarge() {
        #expect(RecapNumbersPage.saysAfter(164, large: true) < 0.5 && RecapNumbersPage.saysAfter(164, large: false) > RecapGrowth(164).duration)
    }

    @Test("a grade in words doesn't shrink its subject's name on the report card: it takes a second line")
    func nameBesideWords() throws {
        let name = { (raw: String, shown: String) in
            var r = YearRecap.sample
            r.reportCard = [.init(subject: subject(raw), shown: shown)]
            return try Self.whites(drawn(.reportCard, r))
        }
        let words = try name("Magyar nyelv és irodalom", "Jól megfelelt") - name(" ", "Jól megfelelt")
        let short = try name("Magyar nyelv és irodalom", "Jó") - name(" ", "Jó")
        #expect(Double(words) > Double(short) * 0.9, "\(words) of \(short)")
    }

    @Test("the personality's picture keeps its margins with a name of two lines and every number", arguments: Persona.allCases)
    func personaMargins(_ p: Persona) throws {
        var c = RecapShare.content(.persona, of: .sample, grades: false)
        (c.persona, c.emoji, c.personaText) = (p.name, p.emoji, RecapShare.text(p))
        for best in ["Matematika", "Asztali és mobil alkalmazások fejlesztése és tesztelése"] {
            c.best = best
            let renderer = ImageRenderer(content: RecapFinalePicture(content: c).frame(width: 360))
            renderer.proposedSize = ProposedViewSize(width: 360, height: 640)
            #expect(try #require(renderer.uiImage).size.height <= 640, "\(best)")

            var year = RecapShare.content(.summary, of: .sample, grades: false)
            (year.persona, year.emoji, year.best) = (p.name, p.emoji, best)
            let whole = ImageRenderer(content: RecapFinalePicture(content: year).frame(width: 360))
            whole.proposedSize = ProposedViewSize(width: 360, height: 640)
            let height = try #require(whole.uiImage).size.height
            #expect(height <= 640, "the year, \(best): \(height)")
        }
    }

    @Test("the arrow: up or down against the half-year grade, none without one, without a number, or unchanged")
    func arrows() {
        let final = { (level: Int?, half: Int?) in YearRecap.Final(subject: subject("etika"), shown: level.map(String.init) ?? "Megfelelt", level: level, half: half) }
        #expect(RecapReportCardPage.step(final(4, 3)) == 1 && RecapReportCardPage.step(final(5, 2)) == 1)
        #expect(RecapReportCardPage.step(final(3, 4)) == -1)
        #expect([final(4, 4), final(4, nil), final(nil, 4), final(nil, nil)].allSatisfy { RecapReportCardPage.step($0) == 0 })
    }

    @Test("the report card has landed within 3 seconds, however many subjects", arguments: [1, 2, 10, 20, 40])
    func landing(_ count: Int) throws {
        let delays = (0..<count).map { RecapReportCardPage.delay($0, of: count) }
        #expect(try delays == delays.sorted() && delays.at(0) <= 0.5 && RecapReportCardPage.delay(count, of: count) <= 2.2)
    }

    @Test("the report card read out: every grade, the half-year one where it differs")
    func reportCardSpoken() {
        #expect(RecapReportCardPage.spoken(.sample).hasPrefix("Digitális kultúra: 5. Testnevelés: 5. Angol nyelv: 5, félévkor 4."))
        #expect(RecapCopy.story(.reportCard, .sample).spoken.contains("A bizonyítványod átlaga 3,90.") && !RecapCopy.story(.reportCard, thin()).spoken.contains("átlaga"))
    }

    @Test("nothing gives the personality away before the flip; after it the card is read whole")
    func secret() {
        let r = YearRecap.sample, back = RecapPersonaPage.spoken(r, flipped: false), front = RecapPersonaPage.spoken(r, flipped: true)
        for p in Persona.allCases { #expect(!back.contains(p.name) && !back.contains(p.emoji) && !back.contains(p.text), "\(p)") }
        #expect(front.contains(r.persona.name) && front.contains(r.persona.text))
    }

    @Test("the pages with the most on them fit an iPhone SE between the player's bars and buttons; so does a report card of 10",
          arguments: [CGFloat(375), 414], [RecapPage.reportCard, .persona, .summary, .pressure, .duel, .missed, .nemesis])
    func pagesFit(_ width: CGFloat, _ page: RecapPage) throws {
        for r in [YearRecap.sample, crowded, thin()] where page != .reportCard || r.reportCard.count <= 10 {
            let renderer = ImageRenderer(content: RecapPageView(page: page, recap: r, motion: .still, answered: {}, again: {}).environment(\.dynamicTypeSize, .large).environment(\.colorScheme, .dark))
            renderer.proposedSize = ProposedViewSize(width: width, height: 520)
            let image = try #require(renderer.uiImage)
            #expect(image.size.height <= 520.5 && image.size.width <= width + 0.5, "\(r.reportCard.count): \(image.size)")
            #expect(try Self.whites(#require(image.cgImage)) > 300, "\(page) \(r.firstName): it had to scroll")
        }
    }

    @Test("every personality's card fits the smallest phone, by its text at full size", arguments: Persona.allCases)
    func cardFits(_ p: Persona) throws {
        let renderer = ImageRenderer(content: RecapFinaleFace(emoji: p.emoji, name: p.name, text: p.text, small: true).environment(\.dynamicTypeSize, .large))
        renderer.proposedSize = ProposedViewSize(width: 375 - 2 * 24 - 2 * 20, height: nil)
        #expect(try #require(renderer.uiImage).size.height <= 310 - 2 * 20, "the card at its lowest")
    }

    @Test("iOS ends the app at \u{201E}Kép mentése\u{201D} without this text")
    func photoPermission() {
        #expect(Bundle.main.object(forInfoDictionaryKey: "NSPhotoLibraryAddUsageDescription") as? String
            == "A Firka csak akkor ment képet a fotóid közé, ha te megosztásnál ezt választod.")
    }

    /// How many pixels are pure white: text and shapes, never the page's colour (nor a ScrollView, which isn't drawn).
    static func whites(_ cg: CGImage) throws -> Int {
        var pixels = [UInt8](repeating: 0, count: cg.width * cg.height * 4)
        let context = CGContext(data: &pixels, width: cg.width, height: cg.height, bitsPerComponent: 8, bytesPerRow: cg.width * 4,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        try #require(context).draw(cg, in: CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
        // a plain loop over the memory: these tests look at a hundred million pixels, in a debug build
        return pixels.withUnsafeBufferPointer { all in
            let p = all.baseAddress!, end = all.count
            var i = 0, n = 0
            while i < end {
                if p[i] > 250, p[i + 1] > 250, p[i + 2] > 250 { n += 1 }
                i += 4
            }
            return n
        }
    }
}

extension Global {
    /// Renames are kept in UserDefaults.
    @Suite("Recap share names") @MainActor struct RecapShareNames {
        @Test("a subject renamed on this phone goes on a picture by KRÉTA's name: the own one may name its teacher")
        func renamed() {
            Renames.shared.subjects["Kvantumtánc"] = "Tánc (Tamara néni)"
            defer { Renames.shared.subjects["Kvantumtánc"] = nil }
            var r = YearRecap.sample
            (r.top[0].subject, r.reportCard[0].subject) = (subject("kvantumtánc"), subject("kvantumtánc"))
            for picture in RecapShare.Picture.allCases {
                #expect(!"\(RecapShare.content(picture, of: r, grades: true))".contains("Tamara"))
            }
            #expect(RecapShare.content(.summary, of: r, grades: true).best == "Kvantumtánc")
        }
    }
}
