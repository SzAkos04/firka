import SwiftUI

/// Negyvenöt ("forty-five"): a lesson is 45 minutes, so the app is an instrument with as many ticks. What is on now is
/// black, heavy and lit; the rest is light and stands on the ground, without cards.
enum Negyvenot {
    /// A tick that is still to go, and one that has gone out.
    static let live = Color(hex: 0xB9F227), out = Color(light: 0x3D463F, dark: 0x465049)
    /// Second-level text on the instrument.
    static let quiet = Color(hex: 0xA2ACA5)
    /// A ruler's ticks that are over.
    static let passed = Color(light: 0xA3ABA5, dark: 0x56605A)
    /// Who substitutes, on the ground and on a raised row.
    static let substitute = Color(light: 0x9A4400, dark: 0xFFB04A)

    typealias Ground = Kihegyezve.Ground
    typealias StripGround = Kihegyezve.StripGround
    typealias Summary = Kihegyezve.Summary

    /// None but iOS's highlight under the finger.
    struct Card: View { var body: some View { CardBackground(fill: .clear) } }

    /// The instrument is drawn by the card itself: it is wider than its row.
    struct NowGround: View { var body: some View { Color.clear } }

    /// How far the instrument and the raised rows reach out of a row, which starts and ends 20 pt from the screen's edges.
    static let reach: CGFloat = 8

    // MARK: The lesson card

    struct NowCard: View {
        let c: NowContent
        @Environment(\.theme) private var theme
        @Environment(\.dynamicTypeSize) private var type
        @Environment(\.accessibilityReduceMotion) private var still
        /// How many of the lit ticks are on, 0…1: they light up one after the other as the card appears.
        @State private var shown = 0.0

        var body: some View {
            let s = theme.style, dial = Dial(minutes: c.minutes, left: c.minutesLeft, bell: c.bell)
            let stacked = type > .xLarge, large = type.isAccessibilitySize
            let words = VStack(alignment: .leading, spacing: 0) {
                let room = (c.minutesLeft != nil || c.shortRoom == nil ? c.room : nil).map { $0.count > 16 ? $0 : $0.unbroken }
                Text([c.title, room].compactMap { $0 }.joined(separator: ", ")).font(.subheadline.weight(.medium)).foregroundStyle(quiet)
                WholeWords(text: c.subject).padding(.top, 3)
                if let sub = c.substitute { Text(sub).font(.subheadline.weight(.medium)).foregroundStyle(s.onChip).padding(.top, 5) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .leading, spacing: 0) {
                if stacked {
                    VStack(alignment: .leading, spacing: 18) { words; lead(.leading) }
                } else {
                    HStack(alignment: .top, spacing: 10) { words; lead(.trailing).fixedSize() }
                }
                if let line = c.line { Text(line.replacingOccurrences(of: "–", with: "\u{2060}–\u{2060}")).font(.subheadline.weight(.semibold).monospacedDigit()).dynamicTypeSize(...DynamicTypeSize.accessibility3).padding(.top, 12) }
                Spacer(minLength: c.then == nil ? 0 : 16)
                if let then = c.then {
                    s.onHero.opacity(0.2).frame(height: 1)
                    Then(then: then).padding(.top, 9)
                        .modifier(OpensNext())
                }
            }
            .padding(EdgeInsets(top: 40, leading: large ? 32 : 38, bottom: 38, trailing: large ? 32 : 36))
            .frame(minHeight: c.then == nil ? 186 : 236)
            .fixedSize(horizontal: false, vertical: true)  // the spacer only fills that
            .foregroundStyle(s.onHero)
            .background {
                Bezel(dial: dial, shown: shown)
                    .background { CardBackground(fill: s.hero, radius: Bezel.corner) }
            }
            .padding(.horizontal, -reach).padding(.vertical, -10)  // over its row's insets
            .onAppear { if still { shown = 1 } else { withAnimation(.linear(duration: 0.6)) { shown = 1 } } }
            .onDisappear { shown = 0 }
        }

        /// The large number: the minutes left, or the room to go to before the lesson.
        @ViewBuilder private func lead(_ side: HorizontalAlignment) -> some View {
            let minutes = c.minutesLeft != nil
            if let lead = c.minutesLeft.map(String.init) ?? c.shortRoom {
                let size: CGFloat = !minutes ? 60 : lead.count > 2 ? 72 : 104
                VStack(alignment: side, spacing: 12) {
                    Numeral(text: lead, size: size, tracking: -0.067)
                        .contentTransition(still ? .identity : .numericText(countsDown: true))
                        .animation(still ? nil : .snappy, value: lead)
                    Text(minutes ? "perc, \(c.until)" : "terem").font(.subheadline.weight(.semibold).monospacedDigit()).lineLimit(1).minimumScaleFactor(0.6)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(minutes ? "\(lead) perc van hátra, \(c.start), \(c.end)" : "\(lead) terem")
            }
        }
    }

    /// "Utána Testnevelés 10:45 · 128"
    private struct Then: View {
        let then: NowContent.After

        var body: some View {
            let next = Text("Utána").font(.subheadline).foregroundStyle(quiet)
            let name = Text(then.subject).tracking(-0.4)
            let place = Text(then.place).font(.subheadline.weight(.semibold).monospacedDigit()).dynamicTypeSize(...DynamicTypeSize.accessibility3)
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 8) { next; name.themeFont(17, .semibold); Spacer(minLength: 8); place }.lineLimit(1)
                VStack(alignment: .leading, spacing: 2) { next; name.themeFont(17, .semibold); place }
                VStack(alignment: .leading, spacing: 2) { next; name.themeFont(17, .semibold, limit: 1.8); place }
            }
        }
    }

    /// The subject at the largest size that leaves its longest word whole.
    private struct WholeWords: View {
        let text: String
        @Environment(\.theme) private var theme
        @Environment(\.dynamicTypeSize) private var type
        private static let sizes: [CGFloat] = [29, 27, 25, 23, 21, 19, 17, 15]

        var body: some View {
            let font = { (size: CGFloat) in theme.style.face.ui(ThemeStyle.scaled(size, .title1, type, limit: 1.5), .bold) }
            ViewThatFits(in: .horizontal) {
                ForEach(Self.sizes, id: \.self) { size in
                    let f = font(size), tracking = f.pointSize * -0.04
                    let word = text.split(separator: " ").map { ($0 as NSString).size(withAttributes: [.font: f]).width + CGFloat($0.count) * tracking }.max() ?? 0
                    Text(text).font(Font(f)).tracking(tracking).fixedSize(horizontal: false, vertical: true)
                        .frame(idealWidth: word.rounded(.up) + 1, maxWidth: .infinity, alignment: .leading)
                }
            }
            .frame(minHeight: font(Self.sizes[0]).lineHeight, alignment: .leading)  // as high with a smaller name
        }
    }

    /// A number whose box is its digits: nothing over or under them, so that it can stand by other text.
    struct Numeral: View {
        let text: String
        let size: CGFloat
        /// Between the digits, for each point of size.
        var tracking: CGFloat = -0.055
        @Environment(\.theme) private var theme
        @Environment(\.dynamicTypeSize) private var type

        var body: some View {
            let f = theme.style.face.ui(ThemeStyle.scaled(size, .largeTitle, type, limit: 1.15), .black)
            Text(text).font(Font(f)).tracking(f.pointSize * tracking).monospacedDigit().lineLimit(1)
                .padding(.top, f.capHeight - f.ascender).padding(.bottom, f.descender)
        }
    }

    /// The ticks round the lesson card, one for each minute, clockwise from the middle of its top.
    struct Bezel: View, Animatable {
        static let corner: CGFloat = 46
        let dial: Dial
        nonisolated var shown: Double
        nonisolated var animatableData: Double {
            get { shown }
            set { shown = newValue }
        }

        var body: some View {
            Canvas { ctx, size in
                var lit = Path(), dark = Path()
                for i in 0..<dial.count {
                    let t = Dial.tick(i, of: dial.count, in: size, corner: Self.corner)
                    let first = dial.count - dial.lit, on = i >= first && Double(i - first) < shown * Double(dial.lit)
                    if on { lit.move(to: t.outer); lit.addLine(to: t.inner) } else { dark.move(to: t.outer); dark.addLine(to: t.inner) }
                }
                let line = StrokeStyle(lineWidth: 5, lineCap: .round)
                ctx.stroke(dark, with: .color(out), style: line)
                ctx.stroke(lit, with: .color(live), style: line)
            }
            .accessibilityHidden(true)
        }
    }

    // MARK: A lesson

    struct LessonRow: View {
        let c: LessonContent
        @Environment(\.theme) private var theme
        @Environment(\.dynamicTypeSize) private var type
        @Environment(\.colorScheme) private var scheme
        @ScaledMetric(relativeTo: .headline) private var column = 34.0

        var body: some View {
            if let rail = c.rail {
                let s = theme.style, tail = Ruler.tail(rail)
                row(over: Ruler.isOver(rail) && !c.active, block: true)
                    .environment(\.colorScheme, c.active ? .dark : scheme)  // its other colours too, for the black ground
                    .padding(.leading, 12).padding(.trailing, 16).padding(.vertical, 8)
                    .frame(minHeight: Ruler.lesson(rail))
                    .background {
                        CardBackground(fill: c.active ? s.hero : Ruler.isOver(rail) ? .clear : s.card, radius: 18)
                    }
                    .padding(.leading, 26).padding(.trailing, -reach)
                    .padding(.top, 1).padding(.bottom, tail - 1)
                    .background(alignment: .leading) { RulerMarks(marks: Ruler.marks(rail, active: c.active), tail: tail) }
            } else {
                row(over: c.over, block: false).padding(.vertical, 4)
            }
        }

        private func row(over: Bool, block: Bool) -> some View {
            let s = theme.style, on = c.active && block  // on the instrument
            let second = on ? quiet : s.second, main: Color = on ? s.onHero : over ? s.second : .primary
            let number = Group {
                if let n = c.number {
                    Text("\(n)").tracking(-2).themeFont(35, c.active ? .black : .light, as: .headline, limit: 1.5).monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
                        .padding(.vertical, -4)
                } else {
                    Image(systemName: "book.closed").font(.title3)
                }
            }
            .foregroundStyle(on ? live : main)
            .frame(width: column)
            let name = Text(c.name).fontWeight(on ? .bold : .semibold).tracking(-0.3).strikethrough(c.cancelled)
                .foregroundStyle(c.cancelled && !over ? .cancelled : main)
            let words = VStack(alignment: .leading, spacing: 1) {
                type.isAccessibilitySize ? c.marks.reduce(name) { Text("\($0) \(Text(Image(systemName: $1.id)).foregroundStyle($1.color))") } : name
                if !c.details.isEmpty {
                    Text(c.details).font(.subheadline).foregroundStyle(c.substituted && !over ? (on ? s.onChip : substitute) : second)
                }
                if let t = c.test {
                    // an inline image, not a Label: in a List row a Label's icon moves the row's separator
                    Text("\(Image(systemName: "exclamationmark.bubble.fill")) \(t)")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Color.unjustified)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            return Group {
                if type.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 12) { number; Text("\(c.start)–\(c.end)").font(.subheadline.monospacedDigit()).lineLimit(1).minimumScaleFactor(0.5) }
                        words
                    }
                } else {
                    HStack(spacing: block ? 12 : 14) {
                        number
                        words
                        ForEach(c.marks) { Image(systemName: $0.id).foregroundStyle($0.color) }
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(c.start).fontWeight(.semibold)
                            Text(c.end).foregroundStyle(second)
                        }
                        .font(.subheadline.monospacedDigit())
                        .fixedSize()
                    }
                }
            }
            .foregroundStyle(main)
        }
    }

    /// A row's piece of the day's ruler: `marks` over its height but the last `tail`, which are the break's.
    struct RulerMarks: View {
        let marks: [Ruler.Mark]
        /// Under the lesson; a break's own row has none.
        var tail: CGFloat = 0
        @Environment(\.theme) private var theme

        var body: some View {
            let accent = theme.style.accent
            Canvas { ctx, size in
                for m in marks {
                    let y = (m.pause ? size.height - tail + m.at * tail : m.at * (size.height - tail)) + 1.5
                    let width: CGFloat = m.state == .now ? 4 : 2.5
                    var p = Path()
                    p.move(to: CGPoint(x: 2, y: y)); p.addLine(to: CGPoint(x: 2 + m.length, y: y))
                    ctx.stroke(p, with: .color(m.state == .over ? passed : m.state == .now ? accent : .primary), style: StrokeStyle(lineWidth: width, lineCap: .round))
                }
            }
            .frame(width: 30).offset(x: -reach)
            .accessibilityHidden(true)
        }
    }

    /// The break that is on, between two lessons: what is left of it on the ruler, and in words.
    struct BreakRow: View {
        let text: String
        let rail: LessonContent.Rail?
        @ScaledMetric(relativeTo: .headline) private var column = 34.0
        @Environment(\.dynamicTypeSize) private var type

        var body: some View {
            Text(text).font(.subheadline.weight(.semibold).monospacedDigit())
                .frame(maxWidth: .infinity, minHeight: Ruler.rest(rail), alignment: .leading)
                .padding(.leading, type.isAccessibilitySize ? 38 : 50 + column)  // where the lessons' names start
                .background(alignment: .leading) { if let rail { RulerMarks(marks: Ruler.restMarks(rail)) } }
        }
    }

    /// A note's label among the day's lessons, its symbol in the numbers' column. The other themes keep theirs.
    struct Mark: LabelStyle {
        func makeBody(configuration: Configuration) -> some View { Row(label: configuration) }

        private struct Row: View {
            let label: Configuration
            @Environment(\.theme) private var theme
            var body: some View {
                if theme == .negyvenot {
                    HStack(spacing: 14) { label.icon.frame(minWidth: 34); label.title }
                } else {
                    Label(label)
                }
            }
        }
    }

    // MARK: A day

    struct Day: View {
        let c: DayContent
        @Environment(\.theme) private var theme
        @Environment(\.dynamicTypeSize) private var type
        @Environment(\.accessibilityReduceMotion) private var still

        var body: some View {
            let s = theme.style, size = ThemeStyle.scaled(32, .title3, type, limit: 1.3)
            let thin = s.face.ui(size, .light), bold = s.face.ui(size, .black)
            VStack(spacing: 0) {
                Text(c.letter).font(.footnote.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.5).dynamicTypeSize(...DynamicTypeSize.accessibility2)
                    .foregroundStyle(c.selected ? s.onHero : s.second)
                // lit only today; today is dark green while another day is picked
                Number(thin: outline(c.number, thin), bold: outline(c.number, bold), weight: c.selected ? 1 : c.today ? 2 / 3 : 0, line: bold.ascender / bold.lineHeight)
                    .fill(c.selected ? (c.today ? live : s.onHero) : c.today ? s.accent : .primary)
                    .frame(height: bold.lineHeight)
            }
            .padding(.top, 9).padding(.bottom, 9)
            .frame(maxWidth: .infinity, minHeight: 74)
            .background { if c.selected { RoundedRectangle(cornerRadius: 22, style: .circular).fill(s.hero) } }
            .overlay(alignment: .bottom) {
                if c.hasTest { RoundedRectangle(cornerRadius: 2).fill(c.selected ? Color(hex: 0xFF7267) : .unjustified).frame(width: 6, height: 6).padding(.bottom, c.selected ? 5 : 2) }
            }
            .padding(.horizontal, 2)
            .animation(still ? nil : .easeOut(duration: 0.25), value: c.selected)  // the day left as the one picked
        }
    }

    /// A day's number, growing from thin to bold as it is picked: two texts would fade through each other. The font's files are
    /// cut from one variable font, so their outlines have the same points, and what is between them is the weight between.
    private struct Number: Shape {
        let thin: Path, bold: Path
        nonisolated var weight: Double
        /// The baseline, as a share of the height.
        let line: CGFloat
        nonisolated var animatableData: Double { get { weight } set { weight = newValue } }

        nonisolated func path(in r: CGRect) -> Path {
            let p = Negyvenot.blend(thin, bold, weight), fit = min(1, r.width / max(bold.boundingRect.width, 1))
            return p.applying(CGAffineTransform(translationX: r.midX, y: r.minY + line * r.height).scaledBy(x: fit, y: fit))
        }
    }

    /// A text's outline, its middle at 0 and its baseline too.
    nonisolated static func outline(_ text: String, _ font: UIFont) -> Path {
        let kern: CGFloat = -2
        var letters = Array(text.utf16), glyphs = [CGGlyph](repeating: 0, count: letters.count), steps = [CGSize](repeating: .zero, count: letters.count)
        CTFontGetGlyphsForCharacters(font, &letters, &glyphs, letters.count)
        CTFontGetAdvancesForGlyphs(font, .horizontal, glyphs, &steps, glyphs.count)
        var x = -(steps.reduce(0) { $0 + $1.width + kern } - kern) / 2
        return Path { p in
            for (glyph, step) in zip(glyphs, steps) {
                if let g = CTFontCreatePathForGlyph(font, glyph, nil) { p.addPath(Path(g), transform: CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: x, ty: 0)) }
                x += step.width + kern
            }
        }
    }

    /// The outline `t` of the way from `a` to `b`, which have the same points; else the nearer one.
    nonisolated static func blend(_ a: Path, _ b: Path, _ t: Double) -> Path {
        if t <= 0 { return a }
        if t >= 1 { return b }
        var from: [Path.Element] = [], to: [Path.Element] = [], same = true
        a.forEach { from.append($0) }
        b.forEach { to.append($0) }
        func mid(_ p: CGPoint, _ q: CGPoint) -> CGPoint { CGPoint(x: p.x + (q.x - p.x) * t, y: p.y + (q.y - p.y) * t) }
        let path = Path { p in
            for pair in zip(from, to) {
                switch pair {
                case (.move(let a), .move(let b)): p.move(to: mid(a, b))
                case (.line(let a), .line(let b)): p.addLine(to: mid(a, b))
                case (.quadCurve(let a, let c), .quadCurve(let b, let d)): p.addQuadCurve(to: mid(a, b), control: mid(c, d))
                case (.curve(let a, let c, let e), .curve(let b, let d, let f)): p.addCurve(to: mid(a, b), control1: mid(c, d), control2: mid(e, f))
                case (.closeSubpath, .closeSubpath): p.closeSubpath()
                default: same = false
                }
            }
        }
        return same && from.count == to.count ? path : t < 0.5 ? a : b
    }

    // MARK: Averages and grades

    struct Badge: View {
        let c: BadgeContent
        @Environment(\.theme) private var theme
        @ScaledMetric private var grown = 1.0
        @Environment(\.dynamicTypeSize) private var type

        var body: some View {
            let s = theme.style, average = c.kind == .average
            let scale = min(grown, c.kind == .grade ? .infinity : type.isAccessibilitySize ? 1.7 : 1.1)
            let height = c.size * scale * (average ? 1.19 : 1), width = average ? height * 1.36 : height
            let ink = c.grade.map(Color.onGrade) ?? (c.kind == .hidden ? Color.primary : s.second)
            let shape = RoundedRectangle(cornerRadius: height * (average ? 0.28 : 0.31), style: .circular)
            let ticks = average ? AverageScale.tenths(c.text) : nil
            Text(c.text)
                .font(Font(s.face.ui(height * (average ? 0.44 : 0.5), .bold))).tracking(average ? -height * 0.02 : 0).monospacedDigit()
                .minimumScaleFactor(0.4)
                .lineLimit(1)
                .padding(.horizontal, 4)
                .padding(.bottom, ticks == nil ? 0 : height * 0.26)
                .foregroundStyle(ink)
                .frame(width: width, height: height)
                .background { if c.kind == .hidden { shape.strokeBorder(.primary, lineWidth: 2) } else { shape.fill(c.grade.map(Color.grade) ?? s.tile) } }
                .overlay(alignment: .bottom) {
                    if let ticks {
                        // the way to the next whole one, in tenths
                        HStack(spacing: height * 0.052) {
                            ForEach(0..<10, id: \.self) { i in Capsule().fill(ink.opacity(i < ticks ? 1 : 0.26)).frame(width: height * 0.048, height: height * 0.148) }
                        }
                        .padding(.bottom, height * 0.15)
                        .accessibilityHidden(true)
                    }
                }
        }
    }

    struct AverageTop: View {
        let c: AverageTopContent
        @Environment(\.theme) private var theme

        var body: some View {
            Section {
                AveragePanel(c: c)
                    .listRowInsets(EdgeInsets(top: 0, leading: 20, bottom: c.counts.isEmpty ? 12 : 6, trailing: 20))
                    .listRowSeparator(.hidden)
                if !c.counts.isEmpty {
                    CountsSlot(counts: c.counts).listRowInsets(EdgeInsets(top: 6, leading: 20, bottom: 5, trailing: 20)).listRowSeparator(.hidden)
                }
                AverageChart(points: c.points, classAverage: c.classAverage, height: c.counts.isEmpty ? 176 : 114, grades: c.grades)
                    .listRowInsets(EdgeInsets(top: 6, leading: 20, bottom: 2, trailing: 20)).listRowSeparator(.hidden)
                ForEach(c.facts.filter { $0.kind == .counted }) { f in
                    LabeledContent {
                        Text(f.value).themeFont(theme.style.value, .bold, as: .body).monospacedDigit().foregroundStyle(Color.primary)
                    } label: {
                        Text(f.title)
                        if let d = f.detail { Text(d) }
                    }
                    .accessibilityIdentifier(f.id)
                }
            }
        }
    }

    /// The average on the instrument, over a scale from 1 to 5.
    private struct AveragePanel: View {
        let c: AverageTopContent
        @Environment(AppStore.self) private var store
        @Environment(\.theme) private var theme
        @Environment(\.dynamicTypeSize) private var type

        var body: some View {
            let s = theme.style, stacked = type > .xxLarge
            let title = Text(c.summary.title).font(.callout.weight(.semibold))
            let note = c.summary.note.map { Text($0).font(.subheadline).foregroundStyle(quiet) }
            let number = Numeral(text: c.summary.badge.text, size: 100).minimumScaleFactor(0.5).padding(.leading, -4)
            VStack(alignment: .leading, spacing: 0) {
                Group {
                    if stacked {
                        VStack(alignment: .leading, spacing: 16) { VStack(alignment: .leading, spacing: 2) { title; note }; number }
                    } else {
                        VStack(alignment: .leading, spacing: 17) {
                            // a long note under the title, whole
                            ViewThatFits(in: .horizontal) {
                                HStack(alignment: .firstTextBaseline, spacing: 12) { title.fixedSize(); Spacer(minLength: 0); note?.lineLimit(1) }
                                VStack(alignment: .leading, spacing: 2) { title; note?.fixedSize(horizontal: false, vertical: true) }.frame(maxWidth: .infinity, alignment: .leading)
                            }
                            number
                        }
                    }
                }
                .accessibilityElement(children: .combine)
                .overlay(alignment: .bottomTrailing) { if !stacked { expected(.trailing).frame(maxWidth: 104, alignment: .trailing).padding(.bottom, 2) } }
                if stacked { expected(.leading).padding(.top, 18) }
                Scale(marks: AverageScale.marks(average: c.average, rounding: store.rounding), classAverage: c.classAverage)
                    .padding(.top, 24)
                if let f = c.fact(.classAverage), let value = c.classAverage {
                    Under(share: type.isAccessibilitySize ? 0 : AverageScale.share(value)) {
                        // its number of subjects smaller after it, as there is room for one line
                        Text("\(Text(f.title)) \(Text(f.value).bold())\(Text(f.detail.map { " · \($0)" } ?? "").font(.footnote).foregroundStyle(quiet))")
                            .font(.footnote.weight(.medium).monospacedDigit())
                            .multilineTextAlignment(.leading)
                    }
                    .padding(.top, 4)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier(f.id)
                }
            }
            .padding(EdgeInsets(top: 20, leading: 28, bottom: 14, trailing: 28))
            .foregroundStyle(s.onHero)
            .background { RoundedRectangle(cornerRadius: Bezel.corner, style: .circular).fill(s.hero) }
            .padding(.horizontal, -reach)
        }

        @ViewBuilder private func expected(_ side: HorizontalAlignment) -> some View {
            if let f = c.fact(.expected) {
                VStack(alignment: side, spacing: 0) {
                    Text(f.value).tracking(-1).themeFont(26, .bold, as: .title2, limit: 1.6).monospacedDigit()
                    Text(f.title).font(.footnote).foregroundStyle(quiet).multilineTextAlignment(side == .trailing ? .trailing : .leading)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier(f.id)
            }
        }
    }

    /// 1 to 5 in tenths, each in the colour of the grade it rounds to; yours the long white one, the class's a mark under it.
    private struct Scale: View {
        let marks: [AverageScale.Mark]
        let classAverage: Double?
        @ScaledMetric(relativeTo: .footnote) private var digits = 13.0

        var body: some View {
            Canvas { ctx, size in
                func x(_ share: Double) -> CGFloat { 3 + share * (size.width - 6) }
                for m in marks {
                    var p = Path()
                    p.move(to: CGPoint(x: x(m.share), y: m.mine ? 3 : m.whole ? 14 : 20)); p.addLine(to: CGPoint(x: x(m.share), y: 38))
                    ctx.stroke(p, with: .color((m.mine ? .white : Color.grade(m.grade)).opacity(m.lit ? 1 : 0.34)), style: StrokeStyle(lineWidth: m.mine ? 6 : 4, lineCap: .round))
                }
                for n in 1...5 where classAverage.map({ abs($0 - Double(n)) >= 0.14 }) ?? true {  // the class's mark takes its place
                    let edge = n == 1 ? 0 : n == 5 ? size.width : x(Double(n - 1) / 4)
                    ctx.draw(Text("\(n)").font(.system(size: min(digits, 18))).foregroundStyle(quiet), at: CGPoint(x: edge, y: 50), anchor: n == 1 ? .leading : n == 5 ? .trailing : .center)
                }
                if let c = classAverage {
                    let at = x(AverageScale.share(c))
                    ctx.fill(Path { $0.move(to: CGPoint(x: at, y: 46)); $0.addLine(to: CGPoint(x: at + 5.5, y: 55)); $0.addLine(to: CGPoint(x: at - 5.5, y: 55)); $0.closeSubpath() }, with: .color(.white))
                }
            }
            .frame(height: 58)
            .environment(\.colorScheme, .light)  // the bright grade colours: the ground is black in both modes
            .accessibilityHidden(true)
        }
    }

    /// Its content's middle at `share` of the scale's width, as far as it fits.
    private struct Under: Layout {
        let share: Double

        func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
            let s = subviews[0].sizeThatFits(proposal)
            return CGSize(width: proposal.width ?? s.width, height: s.height)
        }
        func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
            let s = subviews[0].sizeThatFits(ProposedViewSize(bounds.size)), x = 3 + share * (bounds.width - 6) - s.width / 2
            subviews[0].place(at: CGPoint(x: bounds.minX + min(max(x, 0), max(bounds.width - s.width, 0)), y: bounds.minY), proposal: ProposedViewSize(s))
        }
    }

    /// Every grade a square, the lowest first, and how many there are of each.
    struct Counts: View {
        let counts: [CountContent]
        @Environment(\.theme) private var theme
        @Environment(\.dynamicTypeSize) private var type
        @State private var width: CGFloat = 374

        var body: some View {
            let all = counts.flatMap { Array(repeating: $0.grade, count: $0.count) }
            let grid = GradeSquares(all.count, width: width), large = type.isAccessibilitySize
            VStack(alignment: .leading, spacing: 8) {
                if !all.isEmpty {
                    Canvas { ctx, _ in
                        let side = grid.pitch * 0.77
                        for (i, g) in all.enumerated() {
                            let r = CGRect(x: CGFloat(i / grid.rows) * grid.pitch, y: CGFloat(i % grid.rows) * grid.pitch, width: side, height: side).insetBy(dx: 0.4, dy: 0.4)
                            let square = Path(roundedRect: r, cornerRadius: side * 0.31)
                            ctx.fill(square, with: .color(.grade(g)))
                            ctx.stroke(square, with: .color(.onGrade(g).opacity(0.35)), lineWidth: 0.8)
                        }
                    }
                    .frame(height: CGFloat(grid.rows) * grid.pitch)
                    .accessibilityHidden(true)
                }
                (large ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 0))) {
                    ForEach(counts) { c in
                        HStack(alignment: .firstTextBaseline, spacing: large ? 14 : 4) {
                            Text("\(c.count)").themeFont(16, .bold, as: .subheadline).monospacedDigit()
                            Text(c.name).font(.footnote)
                        }
                        .lineLimit(1).minimumScaleFactor(0.6)
                        .foregroundStyle(c.count == 0 ? theme.style.second : .primary)
                        .accessibilityElement(children: .combine)
                        if !large, c.grade != counts.last?.grade { Spacer(minLength: 4) }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        }
    }

    struct Setting: View {
        let title: String, symbol: String
        @Environment(\.dynamicTypeSize) private var type
        var body: some View {
            (type.isAccessibilitySize ? AnyLayout.beside(type) : AnyLayout(HStackLayout(spacing: 14))) {
                Image(systemName: symbol).font(.title3).frame(minWidth: 30, minHeight: 36)
                RowTitle(title) { $0.font(.body) }
            }
            .foregroundStyle(Color.primary)
        }
    }
}

// MARK: - What the parts draw, worked out

/// The lesson card's ticks: how many, and how many of them are lit.
struct Dial: Equatable {
    var count: Int, lit: Int

    /// During a lesson its minutes (over an hour, every second one). Else 45, with the minutes to the bell lit once they
    /// are that few.
    init(minutes: Int?, left: Int?, bell: Int?) {
        if let minutes, let left {
            let step = minutes > 60 ? 2 : 1
            count = max((minutes + step - 1) / step, 1)
            lit = min(max((left + step - 1) / step, 0), count)
        } else {
            count = 45
            lit = bell.flatMap { (0...45).contains($0) ? $0 : nil } ?? 0
        }
    }

    /// A tick on a rounded rectangle, `inset` from its edge and `length` long towards its middle.
    static func tick(_ i: Int, of count: Int, in size: CGSize, corner: CGFloat, inset: CGFloat = 9, length: CGFloat = 13) -> (outer: CGPoint, inner: CGPoint) {
        let a = size.width - 2 * inset, b = size.height - 2 * inset, q = min(corner - inset, a / 2, b / 2), arc = .pi * q / 2
        let sides = [a / 2 - q, b - 2 * q, a - 2 * q, b - 2 * q, a / 2 - q]
        var s = (CGFloat(i) + 0.5) * (sides.reduce(0, +) + 4 * arc) / CGFloat(max(count, 1))
        // clockwise: half the top, then a corner and a side in turn; `turn` quarters from the top
        var p = CGPoint(x: a / 2, y: 0), n = CGVector(dx: 0, dy: 1)
        for turn in 0..<5 {
            let along = [CGVector(dx: 1, dy: 0), CGVector(dx: 0, dy: 1), CGVector(dx: -1, dy: 0), CGVector(dx: 0, dy: -1)][turn % 4]
            let inward = CGVector(dx: -along.dy, dy: along.dx)
            let from = [CGPoint(x: a / 2, y: 0), CGPoint(x: a, y: q), CGPoint(x: a - q, y: b), CGPoint(x: 0, y: b - q), CGPoint(x: q, y: 0)][turn]
            if s <= sides[turn] || turn == 4 { (p, n) = (CGPoint(x: from.x + along.dx * s, y: from.y + along.dy * s), inward); break }
            s -= sides[turn]
            if s <= arc {
                let middle = [CGPoint(x: a - q, y: q), CGPoint(x: a - q, y: b - q), CGPoint(x: q, y: b - q), CGPoint(x: q, y: q)][turn], g = s / max(q, 1)
                n = CGVector(dx: inward.dx * cos(g) - along.dx * sin(g), dy: inward.dy * cos(g) - along.dy * sin(g))
                p = CGPoint(x: middle.x - n.dx * q, y: middle.y - n.dy * q)
                break
            }
            s -= arc
        }
        let outer = CGPoint(x: p.x + inset, y: p.y + inset)
        return (outer, CGPoint(x: outer.x + n.dx * length, y: outer.y + n.dy * length))
    }
}

/// The ruler beside a day's lessons: 1.6 pt a minute, a tick every five; a row that needs more height stretches its piece.
enum Ruler {
    struct Mark: Equatable {
        enum State { case over, now, ahead }
        /// Down its part, 0…1: the lesson, or the break under it.
        var at: CGFloat
        var pause: Bool
        var length: CGFloat
        var state: State
    }

    static let minute: CGFloat = 1.6
    private static let step = 5

    /// At least so high: to scale, up to an hour and a half.
    static func lesson(_ r: LessonContent.Rail) -> CGFloat { CGFloat(min(max(r.minutes, 30), 90)) * minute }
    static func isOver(_ r: LessonContent.Rail) -> Bool { r.passed >= r.minutes }
    /// The break is on: the rest of it is the break's own row (`BreakRow`).
    private static func resting(_ r: LessonContent.Rail) -> Bool { isOver(r) && r.pausePassed < (r.pause ?? 0) }
    /// Under the lesson: its break to scale, up to an hour; room for the last tick.
    static func tail(_ r: LessonContent.Rail) -> CGFloat { max(3, CGFloat(min(resting(r) ? r.pausePassed : r.pause ?? 0, 60)) * minute) }

    static func marks(_ r: LessonContent.Rail, active: Bool) -> [Mark] {
        func state(_ m: Int) -> Mark.State { isOver(r) || m < r.passed ? .over : active ? .now : .ahead }
        let total = max(r.minutes, 1)
        // the last one is the bell: none just before it
        var out = Array(stride(from: 0, to: total, by: step)).filter { $0 == 0 || total - $0 >= 3 }
            .map { Mark(at: CGFloat($0) / CGFloat(total), pause: false, length: $0 == 0 ? 22 : 13, state: state($0)) }
        out.append(Mark(at: 1, pause: false, length: 22, state: state(total)))
        let pause = resting(r) ? r.pausePassed : r.pause ?? 0
        return out + within(r.pause ?? 0).filter { $0 < pause }
            .map { Mark(at: CGFloat($0) / CGFloat(pause), pause: true, length: 5, state: $0 < r.pausePassed ? .over : .ahead) }
    }

    /// The rest of a break, in its own row: a tick for each of its minutes, or for so many that they stand apart.
    static func restMarks(_ r: LessonContent.Rail) -> [Mark] {
        let left = (r.pause ?? 0) - r.pausePassed
        guard left > 0 else { return [] }
        let apart = rest(r) / CGFloat(left), step = [1, 2, 5, 10].first { apart * CGFloat($0) >= 7 } ?? 15
        return stride(from: left - left % step, through: step, by: -step)
            .map { Mark(at: 1 - CGFloat($0) / CGFloat(left), pause: false, length: 5, state: .now) }.filter { $0.at * rest(r) >= 4 }
    }
    /// ...and its height: to scale, with room for its words.
    static func rest(_ r: LessonContent.Rail?) -> CGFloat { max(44, CGFloat(min(r.map { ($0.pause ?? 0) - $0.pausePassed } ?? 0, 60)) * minute) }

    private static func within(_ pause: Int) -> [Int] { Array(stride(from: step, to: pause, by: step)).filter { pause - $0 >= 3 } }
}

/// The scale under an average.
enum AverageScale {
    struct Mark: Equatable {
        var share: Double
        /// The grade it rounds to.
        var grade: Int
        var whole: Bool, lit: Bool, mine: Bool
    }

    /// Where a value is between 1 and 5, 0…1.
    static func share(_ value: Double) -> Double { min(max((value - 1) / 4, 0), 1) }

    static func marks(average: Double?, rounding: Rounding) -> [Mark] {
        let mine = average.map { Int((min(max($0, 1), 5) * 10).rounded()) }
        return (10...50).map { t in
            Mark(share: Double(t - 10) / 40, grade: rounding.grade(Double(t) / 10), whole: t % 10 == 0, lit: mine.map { t <= $0 } ?? false, mine: t == mine)
        }
    }

    /// How many tenths of the way to the next whole one an average's text ("4,42") is; nil when it is no number.
    static func tenths(_ text: String) -> Int? {
        Double(text.replacingOccurrences(of: ",", with: ".")).map { Int((($0 - $0.rounded(.down)) * 10 + 0.001).rounded(.down)) }
    }
}

/// Every grade as a square, in columns: the fewest rows whose squares are as small as the design's 144; many more get
/// smaller squares, not a taller block.
struct GradeSquares: Equatable {
    var rows: Int, pitch: CGFloat

    init(_ count: Int, width: CGFloat) {
        func pitch(_ rows: Int) -> CGFloat { width / CGFloat((count + rows - 1) / rows) }
        guard count > 0, width > 0 else { (rows, self.pitch) = (1, 14); return }
        if let r = (1...5).first(where: { pitch($0) >= 10.38 }) { (rows, self.pitch) = (r, min(pitch(r), 14)); return }
        let height: CGFloat = 62
        let best = (6...max(6, count)).max { min(pitch($0), height / CGFloat($0)) < min(pitch($1), height / CGFloat($1)) }!
        (rows, self.pitch) = (best, min(pitch(best), height / CGFloat(best)))
    }
}

// MARK: - Around the lists

/// A day's lessons on the ruler touch each other, with no lines between them; in the other themes nothing changes. `full`: a
/// lesson, as in `plainRowLink`, whose margins this one goes before.
private struct RulerRow: ViewModifier {
    let full: Bool
    @Environment(\.theme) private var theme

    func body(content: Content) -> some View {
        let s = theme.style
        content
            .listRowInsets(s.bare ? EdgeInsets(top: 0, leading: s.edge, bottom: 0, trailing: s.edge) : full && s.fullRows ? EdgeInsets() : s.rowInsets)
            .listRowSeparator(s.bare || !s.separators ? .hidden : .automatic)
            .listRowBackground(Ground())
    }

    /// Without the highlight: the lesson's block has its own.
    private struct Ground: View {
        @Environment(\.theme) private var theme
        var body: some View { if theme.style.bare { Color.clear } else { CardSlot() } }
    }
}

extension View {
    func rulerRow(full: Bool = false) -> some View { modifier(RulerRow(full: full)) }
}

/// The lesson that is on, over the tab bar on the tabs that don't show it; a tap opens Kezdőlap. Only in Negyvenöt, and
/// from iOS 26.1: 26.0 can't take the bar away again once there is no lesson.
struct RunningLesson: ViewModifier {
    @Binding var tab: AppTab
    @Environment(AppStore.self) private var store
    @Environment(\.theme) private var theme
    @State private var now = Date()

    func body(content: Content) -> some View {
        if #available(iOS 26.1, *) {
            let c = theme == .negyvenot && tab != .home && tab != .timetable ? running : nil
            content
                .tabBarMinimizeBehavior(c == nil ? .automatic : .onScrollDown)
                .tabViewBottomAccessory(isEnabled: c != nil) { if let c { Bar(c: c) { tab = .home } } }
                .modifier(EveryHalfMinute { _ in now = Date() })
        } else {
            content
        }
    }

    /// By the rule of Home's card.
    private var running: NowContent? {
        let d = store.data, now = HomeLogic.now(now), hidden = HiddenLessons.shared.isHidden
        let (_, next, day, lessons) = HomeLogic.today(d.lessons, now: now, isHidden: hidden)
        let card = HomeLogic.card(lessons, now: now, next: next, freshness: HomeLogic.freshness(updated: d.updated, syncedWeeks: d.syncedWeeks, now: now),
                                  hidden: d.lessons.filter { $0.start.startOfDay == day && !$0.isEvent && hidden($0) })
        return card.map { NowContent($0, now: now) }.flatMap { $0.minutesLeft == nil ? nil : $0 }
    }

    @available(iOS 26.0, *)
    private struct Bar: View {
        let c: NowContent
        let open: () -> Void
        @Environment(\.tabViewBottomAccessoryPlacement) private var placement

        var body: some View {
            Button(action: open) {
                HStack(spacing: 11) {
                    Ring(share: Double(c.passed ?? 0) / Double(max(c.minutes ?? 0, 1))).frame(width: 30, height: 30)
                    Text(c.subject).font(.callout.weight(.semibold)).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                    Text("\(c.minutesLeft ?? 0) perc").themeFont(18, .bold, as: .callout, limit: 1.3).monospacedDigit().fixedSize()
                }
                .dynamicTypeSize(...DynamicTypeSize.xxLarge)  // the bar's height is iOS's
                .padding(.leading, 10).padding(.trailing, placement == .inline ? 12 : 18)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(c.title): \(c.subject), \(c.minutesLeft ?? 0) perc van hátra")
            .accessibilityHint("Megnyitja a kezdőlapot.")
            .accessibilityIdentifier("runningLesson")
        }
    }

    /// The lesson's ticks in small: 15, those over dim.
    private struct Ring: View {
        let share: Double
        @Environment(\.theme) private var theme

        var body: some View {
            let accent = theme.style.accent
            Canvas { ctx, size in
                for i in 0..<15 {
                    let a = (Double(i) * 24 + 12) * .pi / 180, d = CGVector(dx: sin(a), dy: -cos(a)), m = size.width / 2
                    let p = Path { $0.move(to: CGPoint(x: m + d.dx * 9, y: m + d.dy * 9)); $0.addLine(to: CGPoint(x: m + d.dx * 13.5, y: m + d.dy * 13.5)) }
                    ctx.stroke(p, with: .color(Double(i) < (share * 15).rounded(.down) ? Negyvenot.passed : accent), style: StrokeStyle(lineWidth: 3, lineCap: .round))
                }
            }
            .accessibilityHidden(true)
        }
    }
}
