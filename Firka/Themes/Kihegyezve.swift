import SwiftUI

/// Kihegyezve: iOS's own lists with a wide typeface, and the lesson that is on in the whole accent colour.
enum Kihegyezve {
    struct Ground: View {
        @Environment(\.theme) private var theme
        var body: some View { theme.style.background }
    }

    struct Card: View { var body: some View { CardBackground() } }

    struct NowGround: View {
        @Environment(\.theme) private var theme
        var body: some View { theme.style.hero }
    }

    /// None of its own: one surface with the list.
    struct StripGround: View { var body: some View { Color.clear } }

    struct NowCard: View {
        let c: NowContent
        @Environment(\.theme) private var theme
        @Environment(\.accessibilityReduceMotion) private var still
        @Environment(\.dynamicTypeSize) private var type

        /// The subject's size: its longest word whole on a 375 pt phone, beside the number or on a line of its own. A very long one goes
        /// under the room's 17 pt, by no more than it must: beside the minutes there is more room than beside a room's number.
        static func subjectSize(_ subject: String, _ face: ThemeFont, stacked: Bool = false, minutes: Bool = false) -> CGFloat {
            func fits(_ room: CGFloat) -> CGFloat {
                var size: CGFloat = 27
                for _ in 0..<2 {  // again at the size it gave: a typeface isn't exactly as much narrower as it is smaller
                    let font = face.ui(size, .heavy)
                    let word = subject.split(separator: " ").map { ($0 as NSString).size(withAttributes: [.font: font]).width }.max() ?? 0
                    if word > room { size *= room / word }
                }
                return size
            }
            let size = fits(stacked ? 190 : 166)
            return size >= 17 ? size : min(17, max(12, minutes && !stacked ? fits(180) : size))
        }

        var body: some View {
            let s = theme.style
            let stacked = stackedNumber  // beside each other neither the name nor the number would keep its width
            let words = VStack(alignment: .leading, spacing: 2) {
                Text(c.title).font(.subheadline.weight(.semibold))
                let size = Self.subjectSize(c.subject, s.face, stacked: stacked, minutes: c.minutesLeft != nil)
                WholeWords(text: c.subject, sizes: [size] + [24, 21, 19, 17, 15, 13, 11].filter { $0 < size }) { s.face.ui(ThemeStyle.scaled($0, .title1, type, limit: 1.5), .heavy) }
                if let room = c.room, c.minutesLeft != nil || c.shortRoom == nil { Text(room).themeFont(17, .bold, as: .headline, limit: 1.6) }
                if let line = c.line { Text(line).font(.subheadline.weight(.semibold)).padding(.top, 2) }
            }
            VStack(alignment: .leading, spacing: 11) {
                if stacked {
                    VStack(alignment: .leading, spacing: 8) { words; lead(.leading) }
                } else {
                    HStack(alignment: c.minutesLeft == nil ? .center : .top, spacing: 12) { words.frame(maxWidth: .infinity, alignment: .leading); lead(.trailing) }
                }
                if let sub = c.substitute {  // under both: beside the number a name would break
                    HStack(spacing: 7) { Image(systemName: "person.2.fill").font(.footnote); Text(sub) }
                        .font(.subheadline.weight(.semibold))
                        .dynamicTypeSize(...DynamicTypeSize.accessibility2)  // "Helyettesít:" whole on one line
                        .foregroundStyle(s.onChip)
                        .padding(.horizontal, 11).padding(.vertical, 5)
                        .background(s.chip, in: RoundedRectangle(cornerRadius: 15))
                }
                if let all = c.minutes, let passed = c.passed {
                    VStack(spacing: 6) {
                        ProgressView(value: Double(passed), total: Double(max(all, 1))).progressViewStyle(Bar(color: s.onHero))
                        HStack { Text(c.start); Spacer(minLength: 8); Text(c.end) }.font(.footnote.weight(.semibold).monospacedDigit())
                            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
                    }
                }
                if let then = c.then {
                    s.onHero.opacity(0.35).frame(height: 1)
                    ThenLine(then: then)
                        .modifier(OpensNext())
                        .padding(.top, 5).padding(.bottom, -4)  // in the middle between the line and the card's edge, which has more room
                }
            }
            .fixedSize(horizontal: false, vertical: true)  // a list's row is a hair too low for it with a larger text: the subject ended in "…"
            .foregroundStyle(s.onHero)
            .padding(.vertical, 6)
        }

        /// The large number on the right: the minutes left, or the room to go to before the lesson.
        private var stackedNumber: Bool { type > .xLarge }

        @ViewBuilder private func lead(_ side: HorizontalAlignment) -> some View {
            let minutes = c.minutesLeft != nil
            if let lead = c.minutesLeft.map(String.init) ?? c.shortRoom {
                // the room's number and its word are one thing, the shorter in the middle of the longer; its digits as wide as they are, as they don't count
                VStack(alignment: minutes || stackedNumber ? side : .center, spacing: 0) {
                    (minutes ? Text(lead).monospacedDigit() : Text(lead)).tracking(minutes ? -3 : -1.5).themeFont(minutes ? 62 : 38, .heavy, as: .largeTitle, limit: 1.4)
                        .padding(.vertical, stackedNumber ? 0 : minutes ? -8 : -6)  // its line is higher than its digits
                        .contentTransition(still ? .identity : .numericText(countsDown: true))
                        .animation(still ? nil : .snappy, value: lead)
                    // the room's word about as wide and as dark as its number, which would weigh the card down at the top over a light one
                    if minutes { Text("perc van hátra").font(.subheadline.weight(.semibold)) } else { Text("terem").themeFont(15, .bold, as: .subheadline, limit: 1.6) }
                }
                .fixedSize()
                .accessibilityElement(children: .combine)
            }
        }
    }

    /// The lesson's progress: a thick bar in the card's text colour.
    private struct Bar: ProgressViewStyle {
        let color: Color
        func makeBody(configuration: Configuration) -> some View {
            Capsule().fill(color.opacity(0.28))
                .overlay(alignment: .leading) {
                    GeometryReader { g in Capsule().fill(color).frame(width: max(g.size.height, g.size.width * (configuration.fractionCompleted ?? 0))) }
                }
                .frame(height: 10)
        }
    }

    struct LessonRow: View {
        let c: LessonContent
        @Environment(\.theme) private var theme
        @Environment(\.dynamicTypeSize) private var type
        /// The number's circle grows with it.
        @ScaledMetric(relativeTo: .headline) private var circle = 30.0

        var body: some View {
            let s = theme.style
            let number = Group {
                // a university class has no lesson number: an icon instead of an empty circle
                if let n = c.number { Text("\(n)").themeFont(16, .bold, as: .headline) } else { Image(systemName: "book.closed").font(.caption) }
            }
            .foregroundStyle(c.active ? Color(.systemBackground) : .primary)
            .frame(width: circle, height: circle)
            .background(c.active ? s.accent : s.tile, in: Circle())
            let name = Text(c.name).fontWeight(c.active ? .bold : .medium).strikethrough(c.cancelled).foregroundStyle(c.nameColor)
            let words = VStack(alignment: .leading, spacing: 2) {
                // at the largest sizes the marks follow the name: beside the times they cut them to "8:00–…"
                type.isAccessibilitySize ? c.marks.reduce(name) { Text("\($0) \(Text(Image(systemName: $1.id)).foregroundStyle($1.color))") } : name
                if !c.details.isEmpty { Text(c.details).font(.subheadline).foregroundStyle(.second) }
                if let t = c.test {
                    // an inline image, not a Label: in a List row a Label's icon moves the row's separator
                    Text("\(Image(systemName: "exclamationmark.bubble.fill")) \(t)")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Color.unjustified)  // the red that passes contrast
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Group {
                if type.isAccessibilitySize {
                    // beside each other nothing would keep its width: the name under the number, the times on a line of their own
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 12) { number; Text("\(c.start)–\(c.end)").font(.subheadline.monospacedDigit()).lineLimit(1).minimumScaleFactor(0.6) }
                        words
                    }
                    .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
                } else {
                    HStack(spacing: 12) {
                        number
                        words.alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }  // every row's line from its name, whatever the number
                        ForEach(c.marks) { Image(systemName: $0.id).foregroundStyle($0.color) }
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(c.start).fontWeight(.semibold)
                            Text(c.end).foregroundStyle(.second)
                        }
                        .font(.subheadline.monospacedDigit())
                        .fixedSize()
                    }
                }
            }
            .background { if c.active { RoundedRectangle(cornerRadius: 18).fill(s.now).padding(.leading, -12).padding(.trailing, -32).padding(.vertical, -9) } }
        }
    }

    struct Day: View {
        let c: DayContent
        @Environment(\.theme) private var theme

        var body: some View {
            let s = theme.style, on = Color(.systemBackground)
            VStack(spacing: 2) {
                Text(c.letter).font(.caption.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.5).dynamicTypeSize(...DynamicTypeSize.accessibility2)
                    .foregroundStyle(c.selected ? on : s.second)
                Text(c.number).themeFont(20, c.selected || c.today ? .heavy : .semibold, as: .title3, limit: 1.4)
                    .lineLimit(1).minimumScaleFactor(0.4)  // the largest text shrinks into the tile instead of "…"
                    .foregroundStyle(c.selected ? on : c.today ? s.accent : .primary)
                Circle().fill(c.hasTest ? (c.selected ? on : .unjustified) : .clear).frame(width: 6, height: 6)
            }
            .padding(.top, 8).padding(.bottom, 5)
            .frame(maxWidth: .infinity)
            .background {
                // the picked day is filled, today only tinted unless it's the picked one
                let tile = RoundedRectangle(cornerRadius: 20)
                if c.selected { tile.fill(c.today ? s.accent : .primary) } else if c.today { tile.fill(s.accent.opacity(0.14)) }
            }
            .padding(.horizontal, 3)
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
            let scale = min(grown, c.kind == .grade ? .infinity : type.isAccessibilitySize ? 1.7 : 1.1)
            // an average is wide enough for its four characters at a readable size
            let height = c.size * scale * (c.kind == .average ? (large ? 1.2 : 1.1) : 1)
            let width = c.kind == .average ? height * (large ? 1.62 : 1.4) : height
            Text(c.text)
                .font(Font(s.face.ui(height * (c.kind == .average ? (large ? 0.47 : 0.39) : 0.44), .heavy))).monospacedDigit()
                .tracking(c.kind == .average ? -height * 0.012 : 0)
                .minimumScaleFactor(0.4)
                .lineLimit(1)
                .padding(.horizontal, 4)
                .foregroundStyle(c.grade.map(Color.onGrade) ?? s.second)
                .frame(width: width, height: height)
                .background(c.grade.map(Color.grade) ?? s.tile, in: RoundedRectangle(cornerRadius: height * 0.27))
        }
    }

    struct Summary: View {
        let c: SummaryContent
        @Environment(\.dynamicTypeSize) private var type

        var body: some View {
            // under each other at the largest text, where the badge would leave the title one letter's width
            (type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 16))) {
                BadgeSlot(content: c.badge)
                VStack(alignment: .leading, spacing: 2) {
                    Text(c.title).themeFont(18, .bold, as: .headline, limit: 1.7)
                    if let note = c.note { Text(note).font(.subheadline).foregroundStyle(.second) }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
        }
    }

    struct AverageTop: View {
        let c: AverageTopContent
        @Environment(\.dynamicTypeSize) private var type

        var body: some View {
            Section {
                // lines only between the facts: the badge, the counts and the chart stand for themselves
                SummarySlot(content: c.summary).headerBadgeRow().listRowSeparator(.hidden, edges: .bottom)
                ForEach(c.facts) { f in
                    LabeledContent {
                        Text(f.value).themeFont(16, .bold, as: .body).monospacedDigit().foregroundStyle(Color.primary)
                    } label: {
                        Text(f.title)
                        if let d = f.detail { Text(d).foregroundStyle(.second) }
                    }
                    .padding(.vertical, type.isAccessibilitySize ? 0 : -4)
                    .listRowSeparator(f.id == c.facts.last?.id ? .hidden : .automatic, edges: .bottom)
                    .accessibilityIdentifier(f.id)
                }
                if !c.counts.isEmpty { CountsSlot(counts: c.counts).listRowSeparator(.hidden, edges: .bottom) }
                AverageChart(points: c.points, classAverage: c.classAverage, height: c.chartHeight, grades: c.grades)
            }
        }
    }

    struct Setting: View {
        let title: String, symbol: String
        @Environment(\.theme) private var theme
        @Environment(\.dynamicTypeSize) private var type
        var body: some View {
            let icon = Image(systemName: symbol).foregroundStyle(theme.style.accent)
            if type.isAccessibilitySize {
                (AnyLayout.beside(type)) { icon; RowTitle(title) { $0.font(.body) } }
            } else {
                Label { Text(title) } icon: { icon }
            }
        }
    }

    struct Counts: View {
        let counts: [CountContent]
        @Environment(\.theme) private var theme
        @Environment(\.dynamicTypeSize) private var type

        var body: some View {
            let large = type.isAccessibilitySize  // five columns would break "13" and "5-ös" in two: a line each
            (large ? AnyLayout(VStackLayout(spacing: 6)) : AnyLayout(HStackLayout(spacing: 6))) {
                ForEach(counts) { c in
                    let number = Text("\(c.count)").themeFont(18, .heavy, as: .headline).monospacedDigit()
                    let name = Text(c.name).font(.caption.weight(.medium))
                    Group {
                        if large {
                            HStack { name; Spacer(); number }.padding(.horizontal, 14)
                        } else {
                            VStack(spacing: 1) { number; name }.lineLimit(1).minimumScaleFactor(0.6)
                        }
                    }
                    .foregroundStyle(c.count == 0 ? theme.style.second : Color.onGrade(c.grade))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 7)
                    .background(c.count == 0 ? theme.style.tile : Color.grade(c.grade), in: RoundedRectangle(cornerRadius: 12))
                }
            }
        }
    }
}

/// "Utána Testnevelés 10:45 · 128": the lesson after the card's.
struct ThenLine: View {
    let then: NowContent.After

    var body: some View {
        let next = Text("Utána").font(.subheadline)
        let name = Text(then.subject).font(.body.weight(.bold))
        let place = Text(then.place).font(.subheadline.weight(.semibold).monospacedDigit())
        // under each other where one line is too short: beside the time the name broke into letters
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 8) { next; name; Spacer(minLength: 8); place }.lineLimit(1)
            VStack(alignment: .leading, spacing: 2) { next; name; place }
        }
    }
}
