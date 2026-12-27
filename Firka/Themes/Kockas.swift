import SwiftUI

/// Kockás füzet: a squared school notebook. Tiles on squared paper, a marker for what is now, a pen that circles and
/// scribbles; in dark mode a blackboard. Its shapes (`Pen`) and tiles (`Tile`) are in KockasPen.swift and KockasTile.swift.
enum Kockas {
    static let ink = Color(light: 0x12211B, dark: 0xF2F7F1)
    /// What the pen draws: ink, or chalk.
    static let pen = Color(light: 0x2F6B0A, dark: 0xF2F7F1)
    static let marker = Color(light: 0xDDF45B, dark: 0xB4E334), onMarker = Color(light: 0x12211B, dark: 0x0E1B10)
    /// The paper's squares; those on a tile (the minutes, the chart).
    static let grid = Color(light: 0xD8E3E0, dark: 0x1A3028), cell = Color(light: 0xD9E4E1, dark: 0x35503F)
    static let margin = Color(light: 0xF0A9A2, dark: 0x8A4F49)
    /// A substituted lesson, and the ground of its symbol; a settings row's.
    static let changed = Color(light: 0xA84B00, dark: 0xFFB04A), changedWash = Color(light: 0xFCE9D6, dark: 0x4A3820)
    static let cancelledWash = Color(light: 0xFCE3E0, dark: 0x432826)
    static let wash = Color(light: 0xE4EFDA, dark: 0x2F4A2A)

    struct Ground: View {
        @Environment(\.theme) private var theme
        var body: some View {
            GeometryReader { geo in
                // counted from the screen's corner: the week strip's paper and its list's meet without a step. The picker's
                // pictures, narrower than any phone, keep their own, which scrolls with them.
                let at = geo.size.width < 370 ? .zero : geo.frame(in: .global).origin
                Canvas { ctx, size in ctx.stroke(Pen.squares(size, from: at), with: .color(Kockas.grid), lineWidth: 1) }
            }
            .background(theme.style.background)
        }
    }

    struct Card: View { var body: some View { Tile() } }

    /// The paper: the card is a stack of tiles of its own.
    struct NowGround: View { var body: some View { Color.clear } }

    /// None of its own: the week stands on the same paper as its list.
    struct StripGround: View { var body: some View { Color.clear } }

    struct NowCard: View {
        let c: NowContent
        @Environment(\.theme) private var theme
        @Environment(\.dynamicTypeSize) private var type
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        private var stacked: Bool { type > .xLarge }  // beside each other neither the name nor the number would keep its width
        private var on: Bool { c.minutesLeft != nil }

        var body: some View {
            VStack(spacing: Tile.gap) {
                // the subject as large as its longest word allows, whole on a narrow phone too
                ViewThatFits(in: .horizontal) { lesson(27); lesson(24); lesson(21); lesson(19); lesson(17); lesson(21, broken: true) }
                    .padding(.horizontal, 18).padding(.top, 15).padding(.bottom, 17)
                    .background { Tile(bottom: c.substitute == nil && c.then == nil) }
                if let sub = c.substitute {
                    (AnyLayout.beside(type)) {
                        Symbol(name: "person.2.fill", color: Kockas.changed, ground: Kockas.changedWash)
                        Text(sub).themeFont(16.5, .medium, limit: ThemeStyle.nameLimit).tracking(-0.3).foregroundStyle(Kockas.changed)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .background { Tile(top: false, bottom: c.then == nil) }
                }
                if let then = c.then {
                    Then(then: then)
                        .padding(.horizontal, 16).padding(.vertical, 16)
                        .background { Tile(top: false) }
                        .modifier(OpensNext())
                }
            }
            .foregroundStyle(Kockas.ink)
        }

        /// `broken`: for a word too long for all of them, under each other, the word on two lines.
        private func lesson(_ size: CGFloat, broken: Bool = false) -> some View {
            let stacked = stacked || broken
            // the name's longest word sets what this needs; the rest wraps
            let font = theme.style.face.ui(ThemeStyle.scaled(size, .title1, type, limit: 1.5), .heavy)
            let word = broken ? 0 : c.subject.split(separator: " ").map { (String($0) as NSString).size(withAttributes: [.font: font]).width }.max() ?? 0
            let name = Text(c.subject).themeFont(size, .heavy, as: .title1, limit: 1.5).tracking(-0.8).fixedSize(horizontal: false, vertical: true)
            let words = VStack(alignment: .leading, spacing: 4) {
                // on now: "Most, 121-es terem"; before it the room is large on the right, or a line of its own when it's a word
                Text(on ? [c.title, c.room].compactMap { $0 }.joined(separator: ", ") : c.title).font(.subheadline.weight(.medium)).foregroundStyle(.second).wraps()
                Group { if on { name.marked(reach: 9).padding(.leading, 4) } else { name } }
                    .frame(minWidth: word + (on ? 13 : 0), idealWidth: word + (on ? 13 : 0), maxWidth: .infinity,
                           minHeight: ThemeStyle.scaled(34, .title1, type, limit: 1.5), alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)  // a least height alone may be squeezed to it, over the lines around
                if !on, c.shortRoom == nil, let room = c.room { Text(room).themeFont(17, .semibold, as: .headline, limit: 1.6).wraps() }
            }
            return VStack(alignment: .leading, spacing: 13) {
                if stacked {
                    VStack(alignment: .leading, spacing: 8) { words; lead }
                } else {
                    HStack(alignment: .bottom, spacing: 12) { words; lead.alignmentGuide(.bottom) { $0[.bottom] - 6 } }  // the digits a little lower than the name
                }
                if let all = c.minutes, let passed = c.passed {
                    VStack(spacing: 8) {
                        Minutes(all: all, passed: passed).animation(reduceMotion ? nil : .easeOut(duration: 0.5), value: passed)
                        HStack { Text(c.start); Spacer(minLength: 8); Text(c.end) }.dynamicTypeSize(...DynamicTypeSize.accessibility2)
                    }
                    .font(.system(size: ThemeStyle.scaled(14, .footnote, type), weight: .medium)).foregroundStyle(.second)
                }
                if let line = c.line { Text(line).font(.subheadline.weight(.medium)).foregroundStyle(.second).wraps() }
            }
        }

        /// The large number on the right: the minutes left, or the room to go to before the lesson.
        @ViewBuilder private var lead: some View {
            if let lead = c.minutesLeft.map(String.init) ?? c.shortRoom {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(lead).themeFont(40, .heavy, as: .largeTitle, limit: 1.4).tracking(-1.5)
                        .contentTransition(.numericText(countsDown: true))
                        .animation(reduceMotion ? nil : .snappy, value: lead)
                    Text(on ? "perc" : "terem").themeFont(17, .semibold, as: .headline, limit: 1.6).tracking(-0.3)
                }
                .fixedSize()
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(lead) \(on ? "perc van hátra" : "terem")")
            }
        }
    }

    /// The lesson after the card's: on one line, or under each other where that is too short.
    private struct Then: View {
        let then: NowContent.After
        var body: some View {
            let next = Text("Utána").font(.subheadline).foregroundStyle(.second)
            let name = Text(then.subject).themeFont(16.5, .semibold, limit: ThemeStyle.nameLimit).tracking(-0.3).fixedSize(horizontal: false, vertical: true)
            let place = Text(then.place).themeFont(15, .medium, as: .subheadline).tracking(-0.3).foregroundStyle(.second)
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 12) { next; name; Spacer(minLength: 8); place }.lineLimit(1)
                VStack(alignment: .leading, spacing: 2) { next; name; place }.frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    /// The lesson's minutes: a square for each, scribbled over as they pass.
    private struct Minutes: View {
        let all: Int, passed: Int
        var body: some View {
            Pen.MinuteLayout(minutes: all) {
                Canvas { ctx, size in ctx.stroke(Pen.minuteSquares(all, in: size), with: .color(Kockas.cell), lineWidth: 1.3) }
                Pen.Scribble(minutes: all).trim(from: 0, to: Double(passed) / Double(max(all, 1)))
                    .stroke(Kockas.pen, style: StrokeStyle(lineWidth: 2.6, lineCap: .round, lineJoin: .round))
            }
            .accessibilityHidden(true)  // the minutes left say it
        }
    }

    /// A symbol in a round tint, as large as its row's other marks.
    struct Symbol: View {
        let name: String, color: Color, ground: Color
        var size: CGFloat = 32
        @Environment(\.dynamicTypeSize) private var type
        var body: some View {
            let d = ThemeStyle.scaled(size, .body, type, limit: 1.5)
            Image(systemName: name).font(.system(size: d * 0.47)).foregroundStyle(color)
                .frame(width: d, height: d).background(ground, in: Circle())
                .accessibilityHidden(true)
        }
    }

    /// A note's label among the day's lessons: its symbol in a tint, in the lessons' column. The other themes keep iOS's.
    struct Mark: LabelStyle {
        let ground: Color
        func makeBody(configuration: Configuration) -> some View { Row(label: configuration, ground: ground) }

        private struct Row: View {
            let label: Configuration, ground: Color
            @Environment(\.theme) private var theme
            @Environment(\.dynamicTypeSize) private var type
            var body: some View {
                if theme == .kockas {
                    let d = ThemeStyle.scaled(32, .body, type, limit: 1.5)
                    (AnyLayout.beside(type)) { label.icon.font(.system(size: d * 0.45)).frame(width: d, height: d).background(ground, in: Circle())
                        label.title.fontWeight(ground == .clear ? nil : .medium) }
                } else {
                    Label(label)
                }
            }
        }
    }

    struct LessonRow: View {
        let c: LessonContent
        @Environment(\.dynamicTypeSize) private var type
        /// The number's column, left of the margin line.
        @ScaledMetric(relativeTo: .headline) private var column = 30.0

        var body: some View {
            let large = type.isAccessibilitySize
            let number = Group {
                // a university class has no lesson number: an icon instead of an empty column
                if let n = c.number { Text("\(n)").themeFont(21, .bold, as: .headline).tracking(-0.3).lineLimit(1) } else { Image(systemName: "book.closed").font(.callout) }
            }
            .foregroundStyle(c.active ? Kockas.ink : ThemeStyle.kockas.second)
            let marked = c.active && !c.cancelled
            let name = Text(c.name).strikethrough(c.cancelled).foregroundStyle(marked ? Kockas.onMarker : c.cancelled ? .cancelled : c.substituted ? Kockas.changed : Kockas.ink)
            let words = VStack(alignment: .leading, spacing: 1) {
                Group {
                    // at the largest sizes the marks follow the name: beside the times they cut them to "8:00–…"
                    if marked { name.marked(reach: 8) } else if large { withMarks(name) } else { name }
                }
                .themeFont(16.5, .medium, limit: ThemeStyle.nameLimit).tracking(-0.3)
                if marked, large, !c.marks.isEmpty { HStack { ForEach(c.marks) { Image(systemName: $0.id).foregroundStyle($0.color) } } }
                if !c.details.isEmpty {
                    let changed = c.substituted && !c.cancelled
                    Text(c.details).font(.subheadline.weight(changed ? .medium : .regular)).foregroundStyle(changed ? Kockas.changed : ThemeStyle.kockas.second)
                }
                if let t = c.test {
                    Text("\(Image(systemName: "exclamationmark.bubble.fill")) \(t)").font(.subheadline.weight(.semibold)).foregroundStyle(Color.unjustified)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Group {
                if large {
                    // the margin line at the edge: beside each other nothing would keep its width
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 14) {
                            number
                            Text("\(c.start)–\(c.end)").themeFont(15, .semibold, as: .subheadline).foregroundStyle(Kockas.ink).lineLimit(1).minimumScaleFactor(0.5)
                        }
                        words
                    }
                    .padding(.leading, 28).padding(.trailing, 16).padding(.vertical, 14)
                } else {
                    HStack(spacing: 12) {
                        number.frame(width: column)
                        words.padding(.leading, 9)
                        ForEach(c.marks) { Image(systemName: $0.id).foregroundStyle($0.color) }
                        VStack(alignment: .trailing, spacing: 1) {
                            Text(c.start).themeFont(15, .semibold, as: .subheadline).foregroundStyle(Kockas.ink)
                            Text(c.end).themeFont(15, .regular, as: .subheadline).foregroundStyle(.second)
                        }
                        .tracking(-0.2)
                        .fixedSize()
                    }
                    .padding(.horizontal, 16).padding(.vertical, 12)
                }
            }
            .frame(minHeight: 66 + Tile.gap)
            .fixedSize(horizontal: false, vertical: true)
            .overlay(alignment: .leading) {
                Kockas.margin.frame(width: 1.5).padding(.vertical, Tile.gap / 2).padding(.leading, large ? 14 : column + 24)
            }
        }

        private func withMarks(_ name: Text) -> Text {
            c.marks.reduce(name) { Text("\($0) \(Text(Image(systemName: $1.id)).foregroundStyle($1.color))") }
        }
    }

    struct Day: View {
        let c: DayContent

        var body: some View {
            VStack(spacing: 0) {
                Text(c.letter).themeFont(13, .medium, as: .caption1, limit: 1.4).foregroundStyle(.second).lineLimit(1).minimumScaleFactor(0.5)
                    .background(ThemeStyle.kockas.background, in: RoundedRectangle(cornerRadius: 4))  // small on the paper's lines
                Group {
                    let number = Text(c.number).themeFont(23, c.today ? .heavy : c.selected ? .semibold : .medium, as: .title3, limit: 1.3).tracking(-0.3)
                    // today is marked, the picked day circled: two marks, two meanings
                    if c.today { number.foregroundStyle(Kockas.onMarker).marked(reach: 12) } else { number.foregroundStyle(Kockas.ink) }
                }
                .lineLimit(1).minimumScaleFactor(0.4)
                Circle().fill(c.hasTest ? Color.unjustified : .clear).frame(width: 7, height: 7)
            }
            .padding(.top, 8)
            .frame(maxWidth: .infinity, minHeight: 70)
            .background {
                if c.selected {
                    Pen.Ring().stroke(Kockas.pen, style: StrokeStyle(lineWidth: 2.8, lineCap: .round, lineJoin: .round)).frame(maxWidth: 72)
                }
            }
        }
    }

    struct Badge: View {
        let c: BadgeContent
        @Environment(\.theme) private var theme
        @ScaledMetric private var grown = 1.0  // with the text size setting
        @Environment(\.dynamicTypeSize) private var type

        var body: some View {
            let s = theme.style, large = c.size > 50
            // an average beside a subject's name leaves it its width; under it (accessibility sizes) it may grow
            let scale = min(grown, c.kind == .grade ? .infinity : type.isAccessibilitySize ? 1.7 : 1)
            let ink = c.grade.map(Color.onGrade) ?? s.second, ground = c.grade.map(Color.grade) ?? s.tile
            switch c.kind {
            case .average where large:
                text(39 + (c.size - 56) / 2, .heavy, scale, ink).tracking(-1.6 * scale)
                    .frame(width: (134 + (c.size - 56) * 1.25) * scale, height: (78 + c.size - 56) * scale)
                    .background(ground, in: Ellipse().inset(by: 4.5 * scale))
                    .overlay { Circled(width: 3 * scale) }
            case .average:
                text(c.size * 0.405, .bold, scale, ink).tracking(-0.3)
                    .frame(width: c.size * 1.571 * scale, height: c.size * 0.81 * scale)
                    .background(ground, in: Capsule())
            case .grade:
                text(c.size * 0.5, .bold, scale, ink).padding(.horizontal, c.size * 0.08)
                    .frame(width: c.size * scale, height: c.size * scale)
                    .background(ground, in: Circle())
            case .hidden:
                text(c.size * 0.43, .bold, scale, s.second)
                    .frame(width: c.size * 0.905 * scale, height: c.size * 0.905 * scale)
                    .overlay { Circle().strokeBorder(s.second, style: StrokeStyle(lineWidth: 2, dash: [6, 5])) }
            }
        }

        private func text(_ size: CGFloat, _ weight: UIFont.Weight, _ scale: CGFloat, _ ink: Color) -> some View {
            Text(c.text).font(Font(theme.style.face.ui(size * scale, weight))).lineLimit(1).minimumScaleFactor(0.4).foregroundStyle(ink)
        }
    }

    /// The pen going round what it stands on, once, as it appears.
    private struct Circled: View {
        let width: CGFloat
        @State private var drawn = false
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            Stroke(share: drawn || reduceMotion ? 1 : 0, width: width)
                .onAppear { withAnimation(.easeInOut(duration: 0.5)) { drawn = true } }
                .onDisappear { drawn = false }
        }
    }

    /// The ring at a moment, its body worked out on every frame: an animated `trim` alone goes on outside the main thread, and as a
    /// page's slide back ends iOS 27 shows for a frame what that has last drawn, the ring not begun.
    private struct Stroke: View, Animatable {
        nonisolated var share: Double
        let width: CGFloat
        nonisolated var animatableData: Double { get { share } set { share = newValue } }

        var body: some View { Pen.Ring().trim(from: 0, to: share).stroke(Kockas.pen, style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round)) }
    }

    struct Summary: View {
        let c: SummaryContent
        @Environment(\.dynamicTypeSize) private var type

        var body: some View {
            // under each other at the largest text, where the badge would leave the title one letter's width
            (type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 18))) {
                BadgeSlot(content: c.badge)
                VStack(alignment: .leading, spacing: 1) {
                    Text(c.title).themeFont(c.badge.size > 60 ? 20 : 18, .bold, as: .headline, limit: 1.7).tracking(-0.3).foregroundStyle(Kockas.ink)
                    if let note = c.note { Text(note).font(.subheadline).foregroundStyle(.second) }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    struct AverageTop: View {
        let c: AverageTopContent
        @Environment(\.theme) private var theme
        @Environment(\.dynamicTypeSize) private var type

        /// Jegyek's two averages share a tile; a subject's facts, a single one and large text have a line each.
        static func shares(facts: Int, counts: Int, large: Bool) -> Bool { facts == 2 && counts > 0 && !large }

        var body: some View {
            Section {
                let room: CGFloat = c.counts.isEmpty ? 16.5 : 14.5
                SummarySlot(content: c.summary).listRowInsets(EdgeInsets(top: room, leading: 16, bottom: room, trailing: 16))
                if Self.shares(facts: c.facts.count, counts: c.counts.count, large: type > .xxLarge) {
                    let need = c.facts.map(needs).max() ?? 0
                    // a line each where a narrow phone's halves would break a word
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: Tile.gap) { ForEach(c.facts) { half($0).frame(minWidth: need, idealWidth: need, maxWidth: .infinity) } }
                            .fixedSize(horizontal: false, vertical: true)
                            .overlay { theme.style.background.frame(width: Tile.gap) }
                        VStack(spacing: 0) {
                            half(c.facts[0])
                            theme.style.background.frame(height: Tile.gap)
                            half(c.facts[1])
                        }
                    }
                    .listRowInsets(EdgeInsets())
                } else {
                    ForEach(c.facts) { f in fact(f, title: 16.5, value: 17) }
                }
                if !c.counts.isEmpty { CountsSlot(counts: c.counts) }
                AverageChart(points: c.points, classAverage: c.classAverage, height: c.chartHeight + (c.counts.isEmpty ? 20 : 0), grades: c.grades)
                    .listRowInsets(EdgeInsets(top: 18, leading: 16, bottom: 12, trailing: 16))
            }
            .listSectionSpacing(c.counts.isEmpty ? theme.style.sectionSpacing : .custom(6))  // Jegyek's picker is next, with room of its own
        }

        /// A half's width with its title's longest word whole.
        private func needs(_ f: AverageTopContent.Fact) -> CGFloat {
            func width(_ text: String, _ size: CGFloat, _ weight: UIFont.Weight, _ limit: CGFloat) -> CGFloat {
                (text as NSString).size(withAttributes: [.font: theme.style.face.ui(ThemeStyle.scaled(size, .body, type, limit: limit), weight)]).width.rounded(.up)
            }
            return 32 + 12 + (f.title.split(separator: " ").map { width(String($0), 15, .regular, ThemeStyle.nameLimit) }.max() ?? 0) + width(f.value, 19, .bold, 4)
        }

        private func half(_ f: AverageTopContent.Fact) -> some View {
            fact(f, title: 15, value: 19).padding(.horizontal, 16).padding(.vertical, 11).frame(maxHeight: .infinity)
        }

        private func fact(_ f: AverageTopContent.Fact, title: CGFloat, value: CGFloat) -> some View {
            (AnyLayout.beside(type)) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(f.title).themeFont(title, .regular, limit: ThemeStyle.nameLimit).tracking(-0.3).foregroundStyle(Kockas.ink)
                    if let d = f.detail { Text(d).font(.footnote).foregroundStyle(.second) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Text(f.value).themeFont(value, .bold).tracking(-0.3).foregroundStyle(Kockas.ink).fixedSize()
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier(f.id)
        }
    }

    struct Setting: View {
        let title: String, symbol: String
        @Environment(\.theme) private var theme
        @Environment(\.dynamicTypeSize) private var type
        var body: some View {
            (AnyLayout.beside(type)) {
                Symbol(name: symbol, color: theme.style.accent, ground: Kockas.wash, size: 38)
                RowTitle(title) { $0.themeFont(16.5, .regular, limit: ThemeStyle.nameLimit).tracking(-0.3) }.foregroundStyle(Kockas.ink)
            }
        }
    }

    /// One line: each grade in its circle, how many beside it.
    struct Counts: View {
        let counts: [CountContent]
        @Environment(\.theme) private var theme
        @Environment(\.dynamicTypeSize) private var type

        var body: some View {
            let large = type.isAccessibilitySize  // five would break "13" in two: a line each
            (large ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 0))) {
                ForEach(counts) { c in
                    if !large, c.id != counts.first?.id { Spacer(minLength: 4) }
                    HStack(spacing: 6) {
                        BadgeSlot(content: .init(text: "\(c.grade)", grade: c.grade, size: 28, kind: .grade))
                        Text("\(c.count)").themeFont(17, .bold, as: .headline).tracking(-0.3).lineLimit(1).minimumScaleFactor(0.6)
                            .foregroundStyle(c.count == 0 ? theme.style.second : Kockas.ink)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(c.count), \(c.name)")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private extension View {
    /// A text that takes the lines it needs: its length doesn't count in how large the card's subject may be.
    func wraps() -> some View { fixedSize(horizontal: false, vertical: true).frame(minWidth: 0, idealWidth: 0, maxWidth: .infinity, alignment: .leading) }
}
