import SwiftUI

/// Mérleg ("balance"): what weighs more tips the beam. A lesson's minutes over and left, the subjects at their averages, a subject's
/// grades with the average as the point that holds them level (Balance.swift, drawn by MerlegBeam.swift). Black on white, white on
/// black, without cards: the only colours are the grades' and a change's.
enum Merleg {
    static let ink = Color(light: 0x131313, dark: 0xFFFFFF), onInk = Color(light: 0xFFFFFF, dark: 0x111111)
    /// Who substitutes: on the ground, and on the row that is on.
    static let substitute = Color(light: 0x9A4400, dark: 0xFFB862), substituteOnInk = Color(light: 0xFFB862, dark: 0x9A4400)
    /// A block of the week that isn't the picked day's.
    static let quiet = Color(light: 0xB9B9B3, dark: 0x5E5E61)

    typealias Ground = Kihegyezve.Ground
    typealias Card = Negyvenot.Card
    typealias NowGround = Negyvenot.NowGround
    typealias Setting = Kihegyezve.Setting

    /// From a list's row to the screen's edges.
    private static let edge: CGFloat = 20

    // MARK: Kezdőlap

    struct NowCard: View {
        let c: NowContent
        @Environment(\.dynamicTypeSize) private var type
        @Environment(\.accessibilityReduceMotion) private var still

        var body: some View {
            VStack(alignment: .leading, spacing: 0) {
                Text([c.title, c.minutesLeft == nil && c.shortRoom != nil ? nil : c.room.map { $0.count > 16 ? $0 : $0.unbroken }].compactMap { $0 }.joined(separator: ", "))
                    .font(.headline.weight(.bold)).fixedSize(horizontal: false, vertical: true)
                subject.padding(.leading, -2)
                if let sub = c.substitute { Text(sub).font(.callout.weight(.semibold)).foregroundStyle(substitute).fixedSize(horizontal: false, vertical: true) }
                if let all = c.minutes, let over = c.passed, let left = c.minutesLeft {
                    MinutesBeam(over: Double(over), all: Double(all)).animation(still ? nil : .bouncy(duration: 0.7), value: over).padding(.top, 6)
                    beside("\(over) perc letelt", "\(left) perc, \(c.until)")
                } else {
                    if let room = c.shortRoom { RoomBeam(room: room).padding(.top, 12) }
                    beside(c.line ?? c.start, c.shortRoom == nil ? "" : "terem").padding(.top, c.shortRoom == nil ? 4 : 0)
                }
                if let then = c.then {
                    ink.frame(height: 3).padding(.top, 16)
                    ThenLine(then: then).padding(.top, 13).modifier(OpensNext())
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)  // a list's row can be a hair too low for it: a text would end in "…"
            .foregroundStyle(ink)
        }

        /// On one line as large as it fits, else on more, its longest word whole.
        private var subject: some View {
            let font = { (size: CGFloat) in UIFont.systemFont(ofSize: size, weight: .black) }  // large at every text size
            return ViewThatFits(in: .horizontal) {
                ForEach([62, 58, 54, 50, 46] as [CGFloat], id: \.self) { size in
                    Text(c.subject).font(Font(font(size))).tracking(-size * 0.058).lineLimit(1).fixedSize()
                }
                WholeWords(text: c.subject, sizes: [46, 42, 38, 34, 30, 27, 24, 21, 18], kern: -0.055, font: font).lineSpacing(-6)
            }
        }

        /// What is on the beam's two ends, said; under each other at the largest text.
        private func beside(_ left: String, _ right: String) -> some View {
            (type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) : AnyLayout(HStackLayout(spacing: 8))) {
                Text(left).frame(maxWidth: .infinity, alignment: .leading)
                if !right.isEmpty { Text(right) }
            }
            .font(.callout.weight(.semibold).monospacedDigit())
            .contentTransition(still ? .identity : .numericText()).animation(still ? nil : .snappy, value: left)
            .padding(.top, 7)
        }
    }

    // MARK: Órarend

    /// The row that is on is black from edge to edge.
    struct LessonRow: View {
        let c: LessonContent
        @Environment(\.dynamicTypeSize) private var type
        @Environment(\.colorScheme) private var scheme
        @Environment(\.openRow) private var open
        @ScaledMetric(relativeTo: .headline) private var column = 34.0

        var body: some View {
            let over = c.over || c.rail.map { Ruler.isOver($0) } == true, on = c.active
            let main: Color = on ? onInk : over ? .second(in: .merleg) : ink, second: Color = on ? onInk : .second(in: .merleg)
            let number = Group {
                // a university class has no lesson number
                if let n = c.number { Text("\(n)").tracking(-1.5).themeFont(33, .black, as: .headline, limit: 1.5).monospacedDigit().lineLimit(1).minimumScaleFactor(0.5).padding(.vertical, -4) } else { Image(systemName: "book.closed.fill") }
            }
            .frame(width: column, alignment: .leading)
            let name = Text(c.name).fontWeight(.heavy).tracking(-0.5).strikethrough(c.cancelled).foregroundStyle(c.cancelled && !over && !on ? .cancelled : main)
            let words = VStack(alignment: .leading, spacing: 1) {
                // at the largest sizes the marks follow the name: beside the times they cut them to "8:00–…"
                type.isAccessibilitySize ? c.marks.reduce(name) { Text("\($0) \(Text(Image(systemName: $1.id)).foregroundStyle(on ? onInk : $1.color))") } : name
                if !c.details.isEmpty {
                    let changed = c.substituted && !c.cancelled && !over
                    Text(c.details).font(.subheadline.weight(changed ? .semibold : .regular)).foregroundStyle(changed ? (on ? substituteOnInk : substitute) : second)
                }
                if let t = c.test {
                    Text("\(Image(systemName: "exclamationmark.bubble.fill")) \(t)").font(.subheadline.weight(.semibold)).foregroundStyle(on ? onInk : .unjustified)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Group {
                if type.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 12) { number; Text("\(c.start)–\(c.end)").font(.subheadline.weight(.semibold).monospacedDigit()).lineLimit(1).minimumScaleFactor(0.5) }
                        words
                    }
                } else {
                    HStack(spacing: 12) {
                        number
                        words
                        ForEach(c.marks) { Image(systemName: $0.id).foregroundStyle(on ? onInk : $0.color) }
                        VStack(alignment: .trailing, spacing: 1) { Text(c.start).fontWeight(.bold); Text(c.end).foregroundStyle(second) }
                            .font(.subheadline.monospacedDigit()).fixedSize()
                    }
                }
            }
            .foregroundStyle(main)
            .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
            // in a day's list the row brings its own margins (`rulerRow`), on Home the list has them
            .padding(.vertical, c.rail == nil ? 2 : 12)
            .background { if on { CardBackground(fill: ink).padding(.horizontal, -edge).padding(.vertical, c.rail == nil ? -10 : -1) } }
            .overlay { if open { OpenMark(radius: 0).foregroundStyle(on ? onInk : ink).padding(.horizontal, 6 - edge).padding(.vertical, 5) } }
        }
    }

    /// A day weighs as many blocks as it has lessons.
    struct Day: View {
        let c: DayContent
        @Environment(\.dynamicTypeSize) private var type

        var body: some View {
            let load = c.load ?? []
            VStack(spacing: 0) {
                if c.load != nil {
                    VStack(spacing: 3) { ForEach(load.indices.reversed(), id: \.self) { block(load[$0]).frame(height: Self.height(load.count)) } }
                        .padding(.horizontal, 9).padding(.bottom, 2).frame(height: 92, alignment: .bottom)
                    ink.frame(height: 4)
                }
                VStack(spacing: -1) {
                    Text(c.number).tracking(-1.2).themeFont(27, c.selected ? .black : .bold, as: .title2, limit: 1.3).monospacedDigit()
                    // today, while another day is picked
                    Text([c.letter, load.isEmpty ? nil : "\(DayContent.count(load)) óra"].compactMap { $0 }.joined(separator: ", ")).font(.caption.weight(c.selected || c.today ? .bold : .medium))
                        .underline(c.today && !c.selected).dynamicTypeSize(...DynamicTypeSize.xxLarge)
                }
                .lineLimit(1).minimumScaleFactor(0.5)
                .foregroundStyle(c.selected ? onInk : ink)
                .padding(.vertical, 4).padding(.horizontal, 3).frame(maxWidth: .infinity)
                .background { if c.selected { ink } }
            }
            .overlay(alignment: .topTrailing) { if c.hasTest, !load.contains(where: \.test) { Circle().fill(Color.unjustified).frame(width: 8, height: 8).padding(3) } }  // of no lesson known
        }

        @ViewBuilder private func block(_ b: DayContent.Block) -> some View {
            let color = c.selected ? ink : quiet
            Group {
                switch b.kind {
                case .ahead: Rectangle().fill(b.test ? Color.unjustified : color)
                case .over: Rectangle().strokeBorder(b.test ? Color.unjustified : color, lineWidth: 2)
                case .cancelled: Rectangle().strokeBorder(Color.cancelled, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                }
            }
        }
        /// Of each block, so that all of them stay in their column.
        nonisolated static func height(_ blocks: Int) -> Double { min(8, (90 - 3 * Double(blocks - 1)) / Double(max(blocks, 1))) }
    }

    // MARK: Jegyek

    /// A grade is a weight: round, as on the beam; an average is a subject's block.
    struct Badge: View {
        let c: BadgeContent
        @Environment(\.dynamicTypeSize) private var type
        @ScaledMetric private var grown = 1.0

        var body: some View {
            let average = c.kind == .average, height = c.size * min(grown, c.kind == .grade ? .infinity : type.isAccessibilitySize ? 1.7 : 1.1) * (average ? 1.1 : 1)
            let ground = c.grade.map(Color.grade) ?? ThemeStyle.merleg.tile, text = c.grade.map(Color.onGrade) ?? .second(in: .merleg)
            Text(c.text)
                .font(.system(size: height * (average ? 0.42 : 0.54), weight: .black)).tracking(-height * 0.02).monospacedDigit()
                .minimumScaleFactor(0.4).lineLimit(1).padding(.horizontal, 3)
                .foregroundStyle(c.kind == .hidden ? ink : text)
                .frame(width: average ? height * 1.3 : height, height: height)
                .background {
                    switch c.kind {
                    case .average: Rectangle().fill(ground)
                    case .grade: Circle().fill(ground)
                    case .hidden: Circle().strokeBorder(ink, lineWidth: height > 30 ? 4 : 2.5)
                    }
                }
        }
    }

    typealias Summary = Kihegyezve.Summary

    /// Jegyek: the subjects in balance, then what the average is made of. A subject's own beam is over it already (`SubjectTop`).
    struct AverageTop: View {
        let c: AverageTopContent
        @Environment(\.dynamicTypeSize) private var type

        var body: some View {
            Section {
                if !c.ofSubject {
                    VStack(alignment: .leading, spacing: 9) {
                        if let average = c.average, !c.subjects.isEmpty { SubjectsBeam(subjects: c.subjects, average: average, text: c.summary.badge.text) }
                        else { Text(c.summary.badge.text).themeFont(52, .black, as: .largeTitle, limit: 1.4).foregroundStyle(ink) }
                        (type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline))) {
                            Text(c.summary.title).font(.headline.weight(.heavy))
                            if let note = c.summary.note { Text(note).font(.subheadline).foregroundStyle(.second).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: type.isAccessibilitySize ? .leading : .trailing) }
                        }
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel([c.summary.title, c.summary.badge.text, c.summary.note].compactMap { $0 }.joined(separator: ", "))
                }
                ForEach(c.facts) { f in
                    LabeledContent {
                        Text(f.value).tracking(-1).themeFont(26, .black, as: .title2, limit: 1.7).monospacedDigit().foregroundStyle(ink)
                    } label: {
                        Text(f.title).fontWeight(.semibold)
                        if let d = f.detail { Text(d) }
                    }
                    .accessibilityIdentifier(f.id)
                }
                if !c.counts.isEmpty { CountsSlot(counts: c.counts) }
                AverageChart(points: c.points, classAverage: c.classAverage, height: c.chartHeight, grades: c.grades).listRowSeparator(.hidden)
            }
        }
    }

    /// One bar, each grade as wide as there are many of it.
    struct Counts: View {
        let counts: [CountContent]
        @Environment(\.dynamicTypeSize) private var type

        /// The parts' widths, which leave the rarest room for its words.
        nonisolated static func widths(_ counts: [Int], in width: Double, least: Double = 36) -> [Double] {
            let all = Double(max(counts.reduce(0, +), 1)), free = max(width - least * Double(counts.count), 0)
            return counts.map { least + free * Double($0) / all }
        }

        var body: some View {
            if type.isAccessibilitySize { Kihegyezve.Counts(counts: counts) } else {
                GeometryReader { geo in
                    let widths = Self.widths(counts.map(\.count), in: geo.size.width - 3 * Double(counts.count - 1))
                    HStack(spacing: 3) {
                        ForEach(Array(zip(counts, widths)), id: \.0.id) { c, width in
                            VStack(spacing: 0) {
                                Text("\(c.count)").font(.system(size: 20, weight: .black)).monospacedDigit()
                                Text(c.name).font(.caption.weight(.semibold))
                            }
                            .dynamicTypeSize(...DynamicTypeSize.xLarge).lineLimit(1).minimumScaleFactor(0.6)
                            .foregroundStyle(c.count == 0 ? .second(in: .merleg) : Color.onGrade(c.grade))
                            .frame(width: width, height: 48)
                            .background(c.count == 0 ? ThemeStyle.merleg.tile : Color.grade(c.grade))
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel("\(c.count), \(c.name)")
                        }
                    }
                }
                .frame(height: 48)
            }
        }
    }

    /// The top of a subject's page: its grades on the beam, and "Mi lenne, ha…" right under it, where one can see what it does.
    struct SubjectTop: View {
        let grades: [Grade]
        @Binding var whatIf: [WhatIf]
        @Binding var weight: Int
        @Environment(\.dynamicTypeSize) private var type

        var body: some View {
            let weighted = grades.filter(\.isWeighted).sorted(by: Grade.inTime)
            Section {
                VStack(alignment: .leading, spacing: 9) {
                    WhatIfBeam(grades: weighted.map { .init(grade: $0.number!, percent: $0.weight!) }, whatIf: whatIf, own: grades.average)
                    (type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline))) {
                        Text(line).font(.headline).layoutPriority(1).accessibilityIdentifier("whatIfLine").accessibilityLabel(spoken)
                        if let teacher = grades.teacher?.renamedTeacher { Text(teacher).font(.subheadline).foregroundStyle(.second).frame(maxWidth: .infinity, alignment: type.isAccessibilitySize ? .leading : .trailing) }
                    }
                }
                .listRowSeparator(.hidden)
            }
            Section {
                WhatIfButtons(size: 56) { whatIf.append(WhatIf($0, weight: weight)) }.listRowSeparator(.hidden)
                Picker("Súly", selection: $weight) { ForEach([50, 100, 200, 300], id: \.self) { Text("\($0)%") } }.pickerStyle(.segmented).listRowSeparator(.hidden)
            } header: {
                HStack {
                    SectionTitle("Mi lenne, ha…")
                    Spacer()
                    if !whatIf.isEmpty {
                        Button("Vissza") { whatIf.removeLast() }.accentAction().headerSide(.semibold).textCase(nil)
                            .accessibilityHint("Leveszi az utoljára hozzáadott jegyet.").accessibilityIdentifier("whatIfUndo")
                    }
                }
                .headerRow()
            }
        }

        private var line: String { Self.line(grades.average, grades.average(adding: whatIf), !whatIf.isEmpty, grades.contains(where: \.isWeighted)) }
        /// `onBeam`: the average is beside the beam already.
        nonisolated static func line(_ own: Double?, _ new: Double?, _ trying: Bool, _ onBeam: Bool) -> String {
            guard let own else { return trying ? "Az átlagod \(new?.hu2 ?? "–") lenne." : "Még nincs átlagod" }
            guard trying, let new else { return onBeam ? "Átlag" : "Átlag: \(own.hu2)" }
            return new.hu2 == own.hu2 ? "Marad \(own.hu2)." : "\(own.hu2) helyett \(new.hu2) lenne."
        }
        /// Red: lower than the student's own, as both are shown.
        nonisolated static func fell(_ now: Double, _ own: Double?) -> Bool { own.map { now.hundredths < $0.hundredths } ?? false }
        /// The number beside the beam isn't read by itself.
        private var spoken: String { whatIf.isEmpty && grades.average != nil ? "Átlag, \(grades.average!.hu2)" : line }
    }
}

private extension Color {
    static func second(in theme: AppTheme) -> Color { theme.style.second }
}
