import SwiftUI
import Testing
@testable import Firka

extension Global {
    /// AUD-032 The everyday rows where the UI tests' one wide phone never shows them: beside its chevron a row is 289 pt wide
    /// on a 375 pt phone, 312 pt on a 393 pt one. Heights say what a picture would: one word takes one line whatever the word,
    /// and a row whose text isn't cut grows with it.
    @MainActor @Suite("Rows at narrow widths and large text", .serialized)
    final class RowLayoutTests {
        nonisolated static let widths: [CGFloat] = [289, 312], sizes: [DynamicTypeSize] = [.large, .xxxLarge, .accessibility3]
        let store = AppStore(), day = budapest(2026, 12, 14)

        func height(_ row: some View, _ width: CGFloat, _ size: DynamicTypeSize, _ theme: AppTheme = .kihegyezve) -> CGFloat {
            UIHostingController(rootView: row.environment(\.dynamicTypeSize, size).environment(\.theme, theme).environment(store))
                .sizeThatFits(in: CGSize(width: width, height: 10_000)).height
        }

        func grade(_ name: String, topic: String = "Törtek") -> Grade {
            Grade(id: "g", date: day, recorded: day, subject: Subject(id: name, raw: name), kind: .midYear, value: .grade, number: 5, weight: 100,
                  topic: topic)
        }
        func subject(_ name: String) -> some View { SubjectAverageRow(subject: Subject(id: name, raw: name), grades: [grade(name)], classAverage: 4.21) }
        func message(from sender: String, _ title: String) -> some View {
            MessageRow(message: Message(id: "p1", title: title, author: sender, date: day, html: "Szia", unread: true), sender: sender, starred: true)
        }

        func absence(_ name: String, _ state: Absence.State = .pending, excuse: String? = nil) -> some View {
            AbsenceRow(absence: Absence(id: "a", subject: Subject(id: name, raw: name), date: day, lessonNumber: 4, late: false, state: state, excuse: excuse))
        }

        /// Each row that has a subject's name in it.
        func rows(_ name: String) -> [(row: String, view: AnyView)] {
            let g = grade(name), due = Date().startOfDay.adding(days: 1)
            var late = AbsenceStats([])
            (late.justified, late.lates, late.unknownLates) = (1, 1, 1)
            var now = lesson("n", day: day, from: 590, subject: name)
            now.room = "121"
            return [("lesson card", AnyView(NowCard(card: .init(kind: .lesson, lesson: now), now: day.addingTimeInterval(600 * 60)))),
                    ("lesson", AnyView(LessonRow(lesson: lesson("l", day: day, from: 645, subject: name)))),
                    ("grade", AnyView(GradeRow(grade: g))),
                    ("new grade", AnyView(NewGradeRow(grade: g, hidden: true, note: nil) {})),
                    ("revealed grade", AnyView(NewGradeRow(grade: g, hidden: false, note: nil, onReveal: {}, onOpen: {}))),
                    ("homework", AnyView(HomeworkRow(hw: Homework(id: "h", subject: g.subject, html: "42. oldal", given: day, due: due), now: Date()))),
                    ("solved homework", AnyView(HomeworkRow(hw: Homework(id: "h", subject: g.subject, html: "42. oldal", given: day, due: due, done: true), now: Date()))),
                    ("subject", AnyView(subject(name))),
                    ("course", AnyView(CourseRow(course: g, hidden: true))),
                    ("exam", AnyView(ExamRow(exam: Exam(id: "e", subject: g.subject, start: day, room: "K.287", kind: "írásbeli", registered: true, result: 5)))),
                    ("absence", AnyView(absence(name))),
                    ("absences", AnyView(AbsenceSubjectRow(name: g.subject.name, stats: late)))]
        }

        @Test("AUD-003 AUD-008 a subject's one-word name is never broken up", arguments: widths, sizes)
        func oneWord(width: CGFloat, size: DynamicTypeSize) {
            for theme in AppTheme.allCases {
                for (long, short) in zip(rows("informatika"), rows("ének")) {
                    let (a, b) = (height(long.view, width, size, theme), height(short.view, width, size, theme))
                    // Mérleg's lesson card sets a short name larger than a long one: only a higher card would be a broken word
                    #expect(theme == .merleg && long.row == "lesson card" ? a - b < 1 : abs(a - b) < 1, "\(theme) \(long.row) at \(Int(width)) pt, \(size): \(a), not \(b)")
                }
            }
        }

        @Observable final class Row { var hidden = true }
        struct Revealing: View {
            let row: Row
            var body: some View {
                let name = "Bevezetés a számításelméletbe 1"
                let g = Grade(id: "g", date: SampleDay.now, recorded: SampleDay.now, subject: Subject(id: name, raw: name), kind: .midYear, value: .grade, number: 5, weight: 100, topic: "Vizsga")
                VStack { NewGradeRow(grade: g, hidden: row.hidden, note: nil, onReveal: {}); Spacer() }.padding(16).background(.white).ignoresSafeArea()
            }
        }

        @Test("a name on two lines beside \"Felfedés\" keeps them, in their place, as the grade is revealed")
        func nameKeepsItsLines() async throws {
            let row = Row(), stage = try Stage(Revealing(row: row), CGSize(width: 382, height: 260))
            defer { stage.close() }
            let name = CGRect(x: 68, y: 10, width: 130, height: 44)  // beside the badge, up to the sparkle
            try await Task.sleep(for: .milliseconds(300))
            let before = try stage.picture(name)
            withAnimation(.snappy) { row.hidden = false }
            let began = CACurrentMediaTime()
            var during: [[UInt8]] = []
            while CACurrentMediaTime() - began < 0.7 {
                try await Task.sleep(for: .milliseconds(16))
                during.append(try stage.picture(name))
            }
            #expect(Motion.differing(before, [UInt8](repeating: 255, count: before.count)) > 0.05, "the name is there")
            #expect(!during.isEmpty)
            for (i, picture) in during.enumerated() { #expect(Motion.differing(picture, before) < 0.02, "picture \(i) of \(during.count)") }
        }

        /// Where each text's lines begin and end, counted in its characters.
        private struct Lines: TextRenderer {
            let seen: @MainActor ([ClosedRange<Int>]) -> Void
            func draw(layout: Text.Layout, in ctx: inout GraphicsContext) {
                let all = layout.map { $0.flatMap(\.characterIndices) }
                if let first = all.first?.min() {
                    let lines = all.compactMap { line in line.min().map { first.distance(to: $0)...first.distance(to: line.max()!) } }
                    MainActor.assumeIsolated { seen(lines) }
                }
                for line in layout { ctx.draw(line) }
            }
        }

        @Test("no word of a settings row is broken at a large text on a 375 pt phone, beside a count, a switch or a handle",
              arguments: AppTheme.allCases)
        func settingsWords(theme: AppTheme) async throws {
            store.data = Snapshot()  // not what a test before left: a university's Egyebek has other rows
            store.data.messageList = (0..<12).map { Message(id: "m\($0)", title: "Szia", author: "Éva", date: day, html: "Szia", unread: true) }
            let screens: [(AnyView, [String])] = [
                (AnyView(MoreView(path: .constant(NavigationPath()))),
                 ["Fiók hozzáadása", "Házi feladatok", "Számonkérések", "Üzenetek, feljegyzések", "Tantárgyak, tanárok átnevezése", "Elrejtett órák", "Beállítások"]),
                (AnyView(NavigationStack { PersonalizationView() }), ["Kezdőlap szakaszai", "Befejezett órák összecsukása", "Megjelenés", "Téma"]),
                // as HomeLayoutView's rows, whose names are on that screen a second time
                (AnyView(ThemeList {
                    ForEach(HomeSection.allCases) { s in
                        HStack(spacing: 8) { Toggle(isOn: .constant(true)) { RowLabel(s.title, systemImage: s.symbol) }; Color.clear.frame(width: 44, height: 44) }
                    }
                }), HomeSection.allCases.map(\.title)),
            ]
            final class Seen { var lines: Set<[ClosedRange<Int>]> = [] }
            let sizes = [DynamicTypeSize.accessibility1, .accessibility3, .accessibility5]
            let stages = try sizes.flatMap { size in
                try screens.map { screen, titles in
                    let seen = Seen()
                    return (size: size, titles: titles, seen: seen, stage: try Stage(
                        screen.textRenderer(Lines { seen.lines.insert($0) }).environment(\.theme, theme).environment(\.dynamicTypeSize, size).environment(store),
                        CGSize(width: 375, height: 2600)))
                }
            }
            defer { stages.forEach { $0.stage.close() } }
            // the lists lay their rows out more than once: drawn again once they have settled (all of them meanwhile), which is what stays
            try await Task.sleep(for: .milliseconds(400))
            for (size, titles, seen, stage) in stages {
                /// Drawn, each line but the last ending with a space.
                func whole(_ title: String) -> Bool {
                    let c = Array(title)
                    return seen.lines.contains { lines in
                        lines.last?.upperBound == c.count - 1 && zip(lines, lines.dropFirst()).allSatisfy { $1.lowerBound == $0.upperBound + 1 && c[$0.upperBound] == " " }
                    }
                }
                seen.lines = []
                stage.window.overrideUserInterfaceStyle = .dark
                await until(2) { titles.allSatisfy(whole) }
                for t in titles { #expect(whole(t), "\(theme), \(size): \(t), \(seen.lines.filter { $0.last?.upperBound == t.count - 1 })") }
            }
        }

        @Test("the lesson card's subject is as large as its longest word allows")
        func cardSubject() {
            for theme in AppTheme.allCases {
                #expect(Kihegyezve.NowCard.subjectSize("Magyar nyelv és irodalom", theme.style.face) == 27, "\(theme): it wraps between its words")
                #expect(Kihegyezve.NowCard.subjectSize("Informatika", theme.style.face) > 23, "\(theme)")
                #expect(Kihegyezve.NowCard.subjectSize("Informatika", theme.style.face, stacked: true) == 27, "\(theme)")
                #expect(Kihegyezve.NowCard.subjectSize("Természettudomány", theme.style.face) < 27, "\(theme): smaller, not broken")
            }
        }

        @Test("all five grades of „Mi lenne, ha…” are on the card, the 1 and the 5 whole, at every text size", arguments: DynamicTypeSize.allCases)
        func whatIfButtons(size: DynamicTypeSize) {
            for theme in AppTheme.allCases {
                let row = WhatIfButtons { _ in }.environment(\.dynamicTypeSize, size).environment(\.theme, theme).environment(store)
                let width = UIHostingController(rootView: row).sizeThatFits(in: CGSize(width: 311, height: 10_000)).width
                #expect(width <= 311, "\(theme), \(size): \(width)")
            }
        }

        @Test("a title of the tutorial isn't broken inside a word", arguments: DynamicTypeSize.allCases)
        func tutorialTitle(size: DynamicTypeSize) {
            for theme in AppTheme.allCases {
                let (long, short) = (height(TutorialTitle(text: "Meglepetésjegyek"), 327, size, theme), height(TutorialTitle(text: "Widgetek"), 327, size, theme))
                #expect(long <= short + 1, "\(theme), \(size): \(long), not \(short)")
            }
        }

        @Test("no real subject's longest word is broken on the lesson card, beside the number on a 375 pt phone",
              arguments: ["történelem és társadalomismeret", "mozgóképkultúra és médiaismeret", "testnevelés és egészségfejlesztés", "komplex természettudomány",
                          "környezetvédelem", "munkavállalói idegen nyelv", "anyagismeret", "élelmiszerismeret", "közlekedésismeret", "számítástechnika"])
        func cardRealWords(subject: String) {
            let face = AppTheme.kihegyezve.style.face
            for (minutes, room) in [(false, 167.0), (true, 182)] {
                let font = face.ui(Kihegyezve.NowCard.subjectSize(subject, face, minutes: minutes), .heavy)
                let word = subject.split(separator: " ").map { ($0 as NSString).size(withAttributes: [.font: font]).width }.max()!
                #expect(word <= room, "\(word) at \(font.pointSize)")
            }
        }

        @Test("the lesson card's subject is whole in a row a hair too low for it, as a list's can be with a larger text", arguments: DynamicTypeSize.allCases)
        func cardSubjectWhole(size: DynamicTypeSize) {
            for theme in AppTheme.allCases {
                for subject in ["állampolgári ismeretek", "történelem és társadalomismeret"] {
                    var l = lesson("l", day: day, from: 535, subject: subject)
                    l.room = "F9"
                    let card = NowCard(card: .init(kind: .lesson, lesson: l), now: day.addingTimeInterval(560 * 60))
                    let full = height(card, 307, size, theme)
                    let low = UIHostingController(rootView: card.environment(\.dynamicTypeSize, size).environment(\.theme, theme).environment(store))
                        .sizeThatFits(in: CGSize(width: 307, height: full - 1)).height
                    #expect(low > full - 2, "\(theme), \(size), \(subject): \(low), not \(full)")
                }
            }
        }

        @Test("before a lesson \"terem\" stands in the middle under the room's number, whatever its digits, and both in the middle of the card's height", arguments: ["21", "7", "121", "F9"])
        func roomOverItsWord(room: String) throws {
            var l = lesson("l", day: day, from: 480, subject: "matematika")
            l.room = room
            let c = NowContent(.init(kind: .nextDay, lesson: l), now: day.addingTimeInterval(-600 * 60))
            let renderer = ImageRenderer(content: Kihegyezve.NowCard(c: c).environment(\.theme, .kihegyezve).environment(\.dynamicTypeSize, .large).frame(width: 340))
            renderer.scale = 2
            let cg = try #require(renderer.cgImage), w = cg.width, h = cg.height
            var rgba = [UInt8](repeating: 0, count: w * h * 4)
            let ctx = try #require(CGContext(data: &rgba, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
            // the ink in the right third, row by row: the number, a gap, the word
            var bands: [ClosedRange<Int>] = [], open = false
            for y in 0..<h {
                let ink = (w * 2 / 3..<w).filter { rgba[(y * w + $0) * 4 + 3] > 100 }
                guard let a = ink.first, let b = ink.last else { open = false; continue }
                if open, let last = bands.popLast() { bands.append(min(last.lowerBound, a)...max(last.upperBound, b)) } else { bands.append(a...b) }
                open = true
            }
            #expect(bands.count == 2, "\(bands)")
            let middle = { (r: ClosedRange<Int>) in Double(r.lowerBound + r.upperBound) / 4 }  // in points
            #expect(try abs(middle(bands.at(0)) - middle(bands.at(1))) < 1.5, "\(bands)")
            // as much room over the number as under its word
            let rows = (0..<h).filter { y in (w * 2 / 3..<w).contains { rgba[(y * w + $0) * 4 + 3] > 100 } }
            let over = try #require(rows.first), under = try h - 1 - #require(rows.last)
            #expect(abs(over - under) <= 4, "\(over / 2) pt over it, \(under / 2) pt under it")
        }

        @Test("Display Zoom, 320 pt wide: no subject's word is broken on the lesson card either, beside the minutes or the room", arguments: AppTheme.allCases)
        func cardWordsZoomed(theme: AppTheme) {
            // beside the same number: a name of one word is on one line, however long
            for (kind, now) in [(HomeLogic.Card.Kind.before, 570.0), (.lesson, 600)] {
                let card = { (subject: String) in
                    var l = lesson("l", day: self.day, from: 590, subject: subject)
                    l.room = "121"
                    return self.height(NowCard(card: .init(kind: kind, lesson: l), now: self.day.addingTimeInterval(now * 60)), theme == .kihegyezve ? 256 : 288, .large, theme)
                }
                #expect(card("informatika") <= card("ének") + 1 && card("testnevelés") <= card("ének") + 1, "\(theme) \(kind): \(card("informatika")), not \(card("ének"))")
            }
        }

        @Test("a new grade's row is as high before its reveal as after: the rows under it stay where they are", arguments: AppTheme.allCases)
        func revealKeepsTheHeight(_ theme: AppTheme) {
            // a name on one line, one on more, one on two only beside "Felfedés"; what a good and what a low grade says
            for name in ["fizika", "Bevezetés a számításelméletbe 1", "magyar nyelv és irodalom"] {
                for topic in ["", "Törtek"] {
                    for (width, size) in [(289, .large), (343, .large), (350, .large), (343, .xxxLarge), (343, .accessibility3)] as [(CGFloat, DynamicTypeSize)] {
                        let g = grade(name, topic: topic)
                        func row(_ hidden: Bool, _ note: String?) -> CGFloat {
                            height(NewGradeRow(grade: g, hidden: hidden, note: note.map { RevealNote(text: $0, good: true) }, onReveal: {}, onOpen: {}), width, size, theme)
                        }
                        let before = row(true, nil)
                        for note in [nil, "Átlag 3,67 → 3,75 ▲"] + (size == .large && width > 300 ? ["Átlag 4,50 → 4,20 · 3 ötössel újra 5-ös"] : []) {
                            #expect(abs(row(false, note) - before) < 0.5, "\(name) \(topic), \(Int(width)) pt, \(size), \(note ?? "no note"): \(before), then \(row(false, note))")
                        }
                    }
                }
            }
        }

        @Test("the substitute's sign stays with the lesson in the narrowest column, under its room where there is no space beside it")
        func signInTheNarrowestColumn() {
            func label(_ substitute: String?, _ width: CGFloat, _ size: DynamicTypeSize) -> CGFloat {
                var l = lesson("l", day: day, from: 480, subject: "informatika", substitute: substitute)
                l.room = "121"
                return height(UprightLabel(lesson: l, room: "121", test: false, look: AppTheme.kihegyezve.block(.now), width: width), width, size)
            }
            #expect(label("Fekete Lili", 58, .large) <= label(nil, 58, .large) + 3, "beside it")
            #expect(label("Fekete Lili", 28, .xxxLarge) > label(nil, 28, .xxxLarge) + 8, "a line more, not gone")
        }

        @Test("Negyvenöt's large average leaves room for the expected grade beside it, zoomed (320 pt) too: smaller there, as large as ever on a 375 pt phone")
        func averageBesideExpected() {
            func top(_ average: String, _ width: CGFloat, expected: Bool) -> CGFloat {
                height(VStack(spacing: 0) { AverageTopSlot(content: AverageTopContent(
                    summary: .init(badge: .init(text: average, grade: 4, size: 56, kind: .average), title: "Átlag", note: nil), average: 4.09, classAverage: nil,
                    facts: expected ? [.init(kind: .expected, title: "Várható bizonyítvány", value: "4,38", id: "a")] : [], counts: [], points: [], grades: [], chartHeight: 150)) }, width, .large, .negyvenot)
            }
            #expect(top("4,09", 280, expected: true) < top("4,09", 280, expected: false) - 5, "320 pt: a smaller number")
            #expect(top("4,09", 335, expected: true) == top("4,09", 335, expected: false), "375 pt: as it was")
        }

        @Test("the tutorial's lesson card has the room Home's has: its subject isn't broken on a 375 pt phone", arguments: [375, 390, 393, 402, 430])
        func tutorialCard(screen: CGFloat) {
            let picture = min(350, screen - 4 * TutorialPage.pictureEdge(screen: screen))
            #expect(picture >= 343, "\(picture)")
            let card = { (width: CGFloat) in
                self.height(NowCard(card: .init(kind: .lesson, lesson: SampleDay.current, then: SampleDay.next), now: SampleDay.now), width - 36, .large)
            }
            #expect(card(picture) == card(400), "Informatika in one line")
        }

        @Test("a subject of one very long word stays inside the lesson card, beside or over its room", arguments: AppTheme.allCases)
        func cardWidth(theme: AppTheme) {
            var l = lesson("l", day: day, from: 590, subject: "villamosenergia-rendszerek")
            l.room = "B204"
            for (kind, now) in [(HomeLogic.Card.Kind.before, 570.0), (.lesson, 600)] {
                let card = NowCard(card: .init(kind: kind, lesson: l), now: day.addingTimeInterval(now * 60)).environment(\.theme, theme).environment(store)
                let size = UIHostingController(rootView: card).sizeThatFits(in: CGSize(width: 343, height: 10_000))
                #expect(size.width <= 343, "\(theme) \(kind): \(size.width)")
            }
        }

        @Test("what an average is made of is never cut", arguments: AppTheme.allCases)
        func averageBasis(theme: AppTheme) {
            func top(_ note: String) -> CGFloat {
                height(VStack { AverageTopSlot(content: AverageTopContent(
                    summary: .init(badge: .init(text: "4,16", grade: 4, size: 56, kind: .average), title: "Összesített átlag", note: note),
                    average: 4.16, classAverage: nil, facts: [], counts: theme == .merleg ? [.init(grade: 4, name: "4-es", count: 19)] : [], points: [], grades: [], chartHeight: 150)) }, 343, .large, theme)
            }
            // several times over: longer than the badge beside it is high
            #expect(top(String(repeating: "19 súlyozott és 1 súly nélküli jegy alapján ", count: 5)) > top("20 jegy alapján") + 20, "\(theme): on more lines")
        }

        @Test("AUD-008 AUD-013 a subject's full name, a message's sender and title, a new grade's type: whole, however long", arguments: widths)
        func nothingCut(width: CGFloat) {
            func taller(_ what: String, _ a: some View, _ b: some View, _ size: DynamicTypeSize) {
                #expect(height(a, width, size) > height(b, width, size) + 1, "\(what) at \(Int(width)) pt, \(size)")
            }
            taller("subject", subject("mozgóképkultúra és médiaismeret"), subject("ének"), .large)
            // both long, as KRÉTA has them
            let film = "mozgóképkultúra és médiaismeret", excuse = "Pályaválasztási célú igazolás"
            taller("an absence's subject", absence(film, .excused, excuse: excuse), absence("ének", .excused, excuse: excuse), .large)
            taller("its excuse", absence(film, .excused, excuse: excuse), absence(film, .excused, excuse: "Orvosi"), .large)
            taller("sender", message(from: "Kovácsné Nagy-Szabó Bernadett", "Szia"), message(from: "Éva", "Szia"), .accessibility3)
            taller("title", message(from: "Éva", "Szülői értekezlet és fogadóóra"), message(from: "Éva", "Szia"), .accessibility3)
            taller("new grade's type", NewGradeRow(grade: grade("ének", topic: "Írásbeli témazáró dolgozat"), hidden: true, note: nil) {},
                   NewGradeRow(grade: grade("ének"), hidden: true, note: nil) {}, .accessibility3)
        }

        @Test("Jegyek's two averages never break a word: side by side where there is room, else a line each", arguments: [DynamicTypeSize.large, .xxLarge])
        func averagesSideBySide(size: DynamicTypeSize) {
            func top(_ first: String, _ width: CGFloat) -> CGFloat {
                height(VStack(spacing: 0) { AverageTopSlot(content: AverageTopContent(
                    summary: .init(badge: .init(text: "4,16", grade: 4, size: 56, kind: .average), title: "Átlag", note: nil), average: 4.16, classAverage: nil,
                    facts: [.init(kind: .expected, title: first, value: "4,80", id: "a"), .init(kind: .classAverage, title: "Osztályátlag", value: "3,90", id: "b")],
                    counts: (1...5).map { .init(grade: $0, name: gradeNames[$0], count: $0) }, points: [], grades: [], chartHeight: 150)) }, width, size, .kockas)
            }
            #expect(abs(top("Várható bizonyítvány", 343) - top("Bizonyítvány", 343)) < 1, "a third line is a broken word")
            #expect(size != .large || top("Várható bizonyítvány", 400) < top("Várható bizonyítvány", 343), "side by side on a wide phone")
        }

        @Test("eight grades, tests among them, and the class average: the subject's row stays inside its card, its name on one line", arguments: widths)
        func fullStrip(width: CGFloat) {
            func row(_ name: String, _ count: Int) -> some View {
                let grades = (0..<count).map { i in
                    var g = grade(name)
                    (g.id, g.number, g.weight) = ("\(i)", i % 5 + 1, i % 3 == 0 ? 200 : 100)
                    return g
                }
                return SubjectAverageRow(subject: Subject(id: name, raw: name), grades: grades, classAverage: 4.21)
            }
            for theme in AppTheme.allCases {
                for size in [DynamicTypeSize.large, .xxxLarge] {
                    let view = row("ének", 8).environment(\.dynamicTypeSize, size).environment(\.theme, theme).environment(store)
                    let wide = UIHostingController(rootView: view).sizeThatFits(in: CGSize(width: width, height: 10_000)).width
                    #expect(wide <= width + 0.5, "\(theme), \(size): \(wide)")
                }
                #expect(abs(height(row("magyar nyelv", 5), width, .large, theme) - height(row("ének", 5), width, .large, theme)) < 1, "\(theme)")
            }
        }

        @Test("AUD-003 the card's \"Utána\" line keeps the next subject's words whole: beside its time and room, or above them", arguments: widths, sizes)
        func then(width: CGFloat, size: DynamicTypeSize) {
            let traits = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(size))
            func line(_ style: UIFont.TextStyle) -> CGFloat { UIFont.preferredFont(forTextStyle: style, compatibleWith: traits).lineHeight }
            for (name, lines) in [("informatika", 1.0), ("magyar nyelv és irodalom", size == .large ? 1 : size == .xxxLarge ? 2 : 4)] {
                for room in ["121", "Tornaterem 1"] {
                    var l = lesson("l", day: day, from: 645, subject: name)
                    l.room = room
                    let then = NowContent(.init(kind: .lesson, lesson: lesson("n", day: day, from: 590), then: l), now: day).then!
                    let most = line(.subheadline) + lines * line(.body) + (size == .accessibility3 ? 2 : 1) * line(.subheadline) + 8
                    #expect(height(ThenLine(then: then), width, size) <= most, "\(name), \(room) at \(Int(width)) pt, \(size)")
                }
            }
        }

        @Test("AUD-009 a lesson's homework and test marks leave its time as it is without them", arguments: widths)
        func timeBesideMarks(width: CGFloat) throws {
            // the row's first line at the largest text: the number and the time
            let line = UIFontMetrics(forTextStyle: .headline)
                .scaledValue(for: 28, compatibleWith: UITraitCollection(preferredContentSizeCategory: .accessibilityExtraExtraExtraLarge))
            func top(_ l: Lesson) throws -> Data {
                let r = ImageRenderer(content: LessonRow(lesson: l).frame(width: width, alignment: .leading).environment(\.dynamicTypeSize, .accessibility5))
                let image = try #require(r.cgImage?.cropping(to: CGRect(x: 0, y: 0, width: width, height: line.rounded(.down))))
                return try #require(UIImage(cgImage: image).pngData())
            }
            var l = lesson("l", day: day, from: 480)
            let plain = try top(l)
            #expect(try top(l) == plain, "the same row, the same picture")
            l.homeworkID = "h"
            #expect(try top(l) == plain, "homework")
            l.testID = "t"
            #expect(try top(l) == plain, "homework and a test")
        }

        /// A Monday far ahead, its countdowns whole ("45:00"): seven lessons from 8:00, the third cancelled, the sixth substituted.
        private func widget(at hour: Int, _ minute: Int, subject: String = "matematika", room: String? = "121") -> WidgetEntryData {
            let monday = budapest(2030, 1, 7)
            let lessons = (0..<7).map { i in
                let start = monday.addingTimeInterval(Double(480 + i * 55) * 60)
                return WidgetLesson(subject: subject, room: room, start: start, end: start.addingTimeInterval(2700), number: i + 1,
                                    cancelled: i == 2, substituted: i == 5)
            }
            return WidgetEntryData(WidgetData(lessons: lessons, syncedWeeks: [monday, monday.adding(days: 7)], updated: monday), at: budapest(2030, 1, 7, hour, minute))
        }

        /// How many of the view's texts end in "…".
        private func cut(_ view: some View, _ width: CGFloat, _ height: CGFloat, _ size: DynamicTypeSize) throws -> Int {
            var texts = 0, cut = 0
            let host = UIHostingController(rootView: view.environment(\.dynamicTypeSize, size).frame(width: width, height: height)
                .onPreferenceChange(Text.LayoutKey.self) { all in
                    MainActor.assumeIsolated { texts = all.count; cut = all.count { $0.layout.isTruncated } }
                })
            let window = UIWindow(windowScene: try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene))
            window.rootViewController = host
            window.isHidden = false
            defer { window.isHidden = true }
            window.layoutIfNeeded()
            #expect(texts > 3, "the texts were seen")
            return cut
        }

        @Test("the widget says a short subject's room, start and end whole, on a 375 pt phone too", arguments: [DynamicTypeSize.large, .xLarge, .xxLarge])
        func widgetTimesWhole(size: DynamicTypeSize) throws {
            for (hour, minute, state) in [(7, 40, "before"), (10, 50, "a lesson"), (11, 32, "a break"), (9, 45, "a free period")] {
                let e = widget(at: hour, minute)
                #expect(try cut(FirkaWidgetView(entry: e, family: .systemSmall), 116, 116, size) == 0, "small, \(state)")
                #expect(try cut(FirkaWidgetView(entry: e, family: .systemMedium), 289, 116, size) == 0, "medium, \(state)")
            }
        }

        @Test("the large widget's day fits its frame: its first line isn't pushed out", arguments: [DynamicTypeSize.large, .xLarge, .xxLarge])
        func widgetDayFits(size: DynamicTypeSize) {
            for room in [292.0, 313] {
                let view = FirkaWidgetView(entry: widget(at: 7, 40), family: .systemLarge)
                let h = UIHostingController(rootView: view.environment(\.dynamicTypeSize, size)).sizeThatFits(in: CGSize(width: 289, height: room)).height
                #expect(h <= room, "\(h) in \(room)")
            }
        }

        @Test("the Live Activity's day keeps its bars in one line beside a name made smaller to fit", arguments: [DynamicTypeSize.large, .xxLarge])
        func dayBarsInLine(size: DynamicTypeSize) {
            func h(_ subject: String) -> CGFloat {
                let e = widget(at: 10, 50, subject: subject, room: nil)
                return height(PassiveDay(state: LessonActivityAttributes.ContentState(lessons: e.day, now: e.date)!), 327, size)
            }
            #expect(abs(h("állampolgári ismeretek") - h("ének")) < 0.5, "\(h("állampolgári ismeretek")), \(h("ének"))")
        }

        @Test("a long subject's name takes a second line in its page's title instead of ending in \"…\"", arguments: AppTheme.allCases)
        func longTitleWraps(theme: AppTheme) async throws {
            func control(_ v: UIView) -> UIView? { "\(type(of: v))".contains("TitleControl") ? v : v.subviews.firstHit(control) }
            let window = UIWindow(windowScene: try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene))
            window.frame = CGRect(x: 0, y: 0, width: 375, height: 812)
            window.rootViewController = UIHostingController(rootView: NavigationStack(path: .constant([1])) {
                Color.clear.navigationDestination(for: Int.self) { _ in Color.clear.fullTitle("Történelem, társadalmi és állampolgári ismeretek") }
            }.environment(\.theme, theme))
            window.isHidden = false
            defer { window.isHidden = true }
            let line = theme.style.barTitle(.large).lineHeight
            await until(3) { (control(window)?.frame.height ?? 0) > line * 1.8 }
            let height = try #require(control(window)).frame.height
            #expect(height > line * 1.8, "\(height), a line is \(line)")
        }
    }
}
