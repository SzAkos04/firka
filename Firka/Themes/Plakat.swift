import SwiftUI

/// Plakát: the year recap's boldness every day. One poster in one colour on top (PlakatField.swift), calm lists under it.
enum Plakat {
    /// Now, and the text on it.
    static let yellow = Color(hex: 0xFFD84A), onYellow = Color(hex: 0x2B1D00), secondOnYellow = Color(hex: 0x6B4300)

    typealias Card = Kihegyezve.Card
    typealias Summary = Kihegyezve.Summary

    struct NowGround: View {
        @Environment(\.theme) private var theme
        var body: some View { PosterGround(color: theme.style.hero, ink: theme.style.onHero) }
    }

    // MARK: Kezdőlap

    struct NowCard: View {
        let c: NowContent
        @Environment(\.theme) private var theme
        @Environment(\.posterTop) private var top
        @Environment(\.dynamicTypeSize) private var type

        /// The flip cards' characters: the minutes left, else the room to go to; none without either.
        nonisolated static func flips(_ c: NowContent) -> [String] { (c.minutesLeft.map(String.init) ?? c.shortRoom ?? "").map(String.init) }

        /// The subject's sizes on one line, the largest that fits.
        static let sizes: [CGFloat] = Array(stride(from: 55, through: 28, by: -3))
        /// On more lines: its longest word whole on a 375 pt phone.
        nonisolated static func wrapped(_ subject: String, _ face: ThemeFont) -> CGFloat {
            let word = subject.split(separator: " ").map { ($0 as NSString).size(withAttributes: [.font: face.ui(36, .black)]).width }.max() ?? 0
            return min(36, 36 * 285 / max(word, 1))
        }

        var body: some View {
            let s = theme.style, flips = Self.flips(c), stacked = type > .xLarge
            VStack(alignment: .leading, spacing: 0) {
                // the flip cards say the room before a lesson
                Text([c.title, c.minutesLeft == nil && c.shortRoom != nil ? nil : c.room.map { $0.count > 16 ? $0 : $0.unbroken }].compactMap { $0 }.joined(separator: ", "))
                    .themeFont(18, .heavy, as: .headline).foregroundStyle(yellow)
                subject
                if flips.isEmpty {
                    if let line = c.line { Text(line).themeFont(18, .semibold, as: .body).padding(.top, 4) }
                    sticker.padding(.top, 12)
                } else {
                    ViewThatFits(in: .horizontal) {
                        // the sticker beside the cards, if need be a little smaller; else under them
                        if c.substitute != nil, !stacked { ForEach(Self.stickers, id: \.self) { lead(flips, sticker: $0) } }
                        VStack(alignment: .leading, spacing: 12) { lead(flips); sticker }
                        // a narrow phone, a long room: when it is goes under the cards
                        VStack(alignment: .leading, spacing: 12) { lead(flips, when: false); when; sticker }
                        VStack(alignment: .leading, spacing: 12) { cards(flips); VStack(alignment: .leading, spacing: 0) { label(flips); when }; sticker }
                    }
                    .padding(.top, 12)
                }
                if let all = c.minutes, let passed = c.passed {
                    Capsule().fill(s.onHero.opacity(0.24)).frame(height: 12)
                        .overlay(alignment: .leading) {
                            GeometryReader { g in Capsule().fill(yellow).frame(width: max(12, g.size.width * CGFloat(passed) / CGFloat(max(all, 1)))) }
                        }
                        .padding(.top, 25)
                        .accessibilityHidden(true)  // the minutes are said
                }
                if let then = c.then {
                    After(then: then).padding(.top, 10)
                        .modifier(OpensNext())
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)  // a list's row can be a hair too low for it: a text would end in "…"
            .foregroundStyle(s.onHero)
            // at the page's top edge to edge, elsewhere in a card
            .padding(.horizontal, top?.poster == true ? 4 : 18).padding(.top, top?.poster == true ? 10 : 12).padding(.bottom, top?.poster == true ? 20 : 14)
        }

        private var subject: some View {
            ViewThatFits(in: .horizontal) {
                ForEach(Self.sizes, id: \.self) { size in
                    Text(c.subject).kerning(-size / 27).themeFont(size, .black, as: .largeTitle, limit: 1).lineLimit(1).fixedSize()
                        .frame(height: size > 45 ? 60 : 60 * size / 50)
                }
                let size = Self.wrapped(c.subject, theme.style.face)
                WholeWords(text: c.subject, sizes: [size] + [32, 28, 25, 22, 19].filter { $0 < size }, kern: -1 / 36) { theme.style.face.ui(ThemeStyle.scaled($0, .largeTitle, type, limit: 1), .black) }
                    .padding(.vertical, 2)
            }
        }

        /// The cards, and what they count beside them.
        private func lead(_ flips: [String], sticker size: CGFloat? = nil, when beside: Bool = true) -> some View {
            (type > .xLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10)) : AnyLayout(HStackLayout(spacing: 16))) {
                cards(flips)
                VStack(alignment: .leading, spacing: 0) {
                    label(flips)
                    if beside { when }
                    if let size, let sub = c.substitute { Sticker(text: sub, size: size).lineLimit(1).fixedSize().padding(.top, 9) }
                }
                .frame(idealWidth: size != nil ? nil : beside ? 100 : c.minutesLeft != nil ? 72 : 50, maxWidth: size == nil ? .infinity : nil, alignment: .leading)  // the least it reads well in
            }
        }

        private func cards(_ flips: [String]) -> some View {
            HStack(spacing: 6) {
                ForEach(flips.indices, id: \.self) { i in FlipCard(text: flips[i], width: flips.count < 3 ? 80 : flips.count == 3 ? 66 : 54) }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(flips.joined())
        }
        private func label(_ flips: [String]) -> some View {
            Text(c.minutesLeft != nil ? "perc van hátra" : "terem").themeFont(22, .black, as: .title3)
                .lineLimit(flips.count < 3 && type <= .xLarge ? 1 : 2).minimumScaleFactor(0.5).fixedSize(horizontal: false, vertical: true)
        }
        private var when: some View {
            Text((c.line ?? c.end).replacingOccurrences(of: "-", with: "\u{2011}")).themeFont(16, .semibold, as: .callout).monospacedDigit().minimumScaleFactor(0.8).fixedSize(horizontal: false, vertical: true)
        }

        private static let stickers: [CGFloat] = [14.5, 13.8, 13.2, 12.6]
        @ViewBuilder private var sticker: some View {
            if let sub = c.substitute { Sticker(text: sub, size: 14.5).fixedSize(horizontal: false, vertical: true) }
        }
    }

    private struct Sticker: View {
        let text: String, size: CGFloat
        @Environment(\.theme) private var theme

        var body: some View {
            HStack(spacing: 6) {
                Image(systemName: "person.2.fill").themeFont(12, .bold, as: .subheadline)
                Text(text).kerning(-0.2).themeFont(size, .heavy, as: .subheadline)
            }
            .foregroundStyle(theme.style.onChip)
            .padding(.leading, 9).padding(.trailing, 10).padding(.vertical, 6)
            .background(theme.style.chip, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .rotationEffect(.degrees(-2.5))
            .padding(.leading, -3)
        }
    }

    /// "Utána Testnevelés 10:45 · 128"
    private struct After: View {
        let then: NowContent.After

        var body: some View {
            let next = Text("Utána").themeFont(17, .semibold, as: .body), name = Text(then.subject).themeFont(19, .black, as: .body)
            let place = Text(then.place).themeFont(17, .bold, as: .body).monospacedDigit()
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 9) { next; name; Spacer(minLength: 8); place }.lineLimit(1)
                VStack(alignment: .leading, spacing: 2) { next; name; place }
            }
        }
    }

    /// One card of a flip clock: when its character changes, the upper half falls over the middle line.
    struct FlipCard: View {
        let text: String
        var width: CGFloat = 80
        @State private var before = ""
        @State private var fall = 1.0
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            Leaves(before: before, text: text, fall: fall, width: width)
                .onChange(of: text) { old, _ in
                    guard !reduceMotion else { return }
                    (before, fall) = (old, 0)
                    withAnimation(.easeInOut(duration: 0.6)) { fall = 1 }
                }
        }

        /// The falling half at a moment of the fall, 0…1: still the old character's upper half, or the new one's lower half; its angle.
        nonisolated static func flap(_ fall: Double) -> (old: Bool, angle: Double) { fall < 0.5 ? (true, -180 * fall) : (false, 180 * (1 - fall)) }
    }

    private struct Leaves: View, Animatable {
        let before: String, text: String
        nonisolated var fall: Double
        let width: CGFloat
        nonisolated var animatableData: Double { get { fall } set { fall = newValue } }
        @Environment(\.theme) private var theme

        var body: some View {
            let flap = FlipCard.flap(fall)
            ZStack {
                half(text, upper: true)
                half(fall < 1 ? before : text, upper: false)
                half(flap.old ? before : text, upper: flap.old).rotation3DEffect(.degrees(flap.angle), axis: (1, 0, 0), perspective: 0.4)
                // the line in the middle, and the pins at its ends
                theme.style.hero.frame(height: 2.5)
                HStack {
                    UnevenRoundedRectangle(bottomTrailingRadius: 3, topTrailingRadius: 3).frame(width: 6, height: 12)
                    Spacer()
                    UnevenRoundedRectangle(topLeadingRadius: 3, bottomLeadingRadius: 3).frame(width: 6, height: 12)
                }
                .foregroundStyle(theme.style.hero)
            }
            .frame(width: width, height: 100)
            .accessibilityHidden(true)  // the card says them together
        }

        private func half(_ text: String, upper: Bool) -> some View {
            // drawn, not a Text: a contrast audit takes the halves lying over each other for texts, hidden from VoiceOver or not
            Canvas { ctx, size in
                let character = ctx.resolve(Text(text).font(.system(size: 84, weight: .black, design: .rounded)).monospacedDigit().foregroundStyle(onYellow))
                let fit = min(1, (size.width - 6) / max(character.measure(in: CGSize(width: 500, height: 500)).width, 1))
                ctx.translateBy(x: size.width / 2, y: size.height / 2)
                ctx.scaleBy(x: fit, y: fit)
                ctx.draw(character, at: .zero)
            }
                .frame(width: width, height: 100)
                .background(yellow, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .mask(alignment: upper ? .top : .bottom) { Rectangle().frame(height: 50) }
        }
    }

    // MARK: Órarend

    struct LessonRow: View {
        let c: LessonContent
        @Environment(\.theme) private var theme
        @Environment(\.dynamicTypeSize) private var type
        @ScaledMetric(relativeTo: .headline) private var tile = 36.0
        @Environment(\.openRow) private var open

        var body: some View {
            let s = theme.style, second = c.active ? secondOnYellow : s.second
            let number = Group {
                // a university class has no lesson number
                if let n = c.number { Text("\(n)").themeFont(19, .black, as: .headline) } else { Image(systemName: "book.closed.fill").font(.subheadline) }
            }
            .foregroundStyle(c.active ? yellow : .primary)
            .frame(width: tile, height: tile)
            .background(c.active ? onYellow : s.tile, in: RoundedRectangle(cornerRadius: tile / 3, style: .continuous))
            let name = Text(c.name).strikethrough(c.cancelled).foregroundStyle(c.active ? onYellow : c.cancelled ? .cancelled : .primary)
            let words = VStack(alignment: .leading, spacing: 1) {
                // at the largest sizes the marks follow the name: beside the times they cut them to "8:00–…"
                (type.isAccessibilitySize ? c.marks.reduce(name) { Text("\($0) \(Text(Image(systemName: $1.id)).foregroundStyle(c.active ? secondOnYellow : $1.color))") } : name)
                    .themeFont(17.5, .bold, as: .body)
                if !c.details.isEmpty {
                    Text(c.details).font(.subheadline.weight(c.substituted ? .bold : .medium))
                        .foregroundStyle(c.active ? secondOnYellow : c.substituted && !c.cancelled ? .substituted : second)
                }
                if let t = c.test {
                    Text("\(Image(systemName: "exclamationmark.bubble.fill")) \(t)")
                        .font(.subheadline.weight(.bold)).foregroundStyle(c.active ? onYellow : .unjustified)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Group {
                if type.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 12) {
                            number
                            Text("\(c.start)–\(c.end)").font(.subheadline.weight(.semibold).monospacedDigit()).foregroundStyle(c.active ? onYellow : .primary)
                                .lineLimit(1).minimumScaleFactor(0.6)
                        }
                        words
                    }
                    .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
                } else {
                    HStack(spacing: type > .xLarge ? 9 : 13) {
                        number
                        words.alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
                        // under each other: beside each other two take a long name's width
                        if !c.marks.isEmpty { VStack(spacing: 4) { ForEach(c.marks) { Image(systemName: $0.id).foregroundStyle(c.active ? secondOnYellow : $0.color) } } }
                        VStack(alignment: .trailing, spacing: 0) {
                            Text(c.start).fontWeight(.bold).foregroundStyle(c.active ? onYellow : .primary)
                            Text(c.end).fontWeight(.medium).foregroundStyle(second)
                        }
                        .font(.callout.monospacedDigit())
                        .fixedSize()
                    }
                    .frame(minHeight: 48)
                }
            }
            .padding(.horizontal, 18).padding(.vertical, 12)
            .background { if c.active { CardBackground(fill: yellow, radius: 20).padding(.vertical, -1) } }  // over the line above it too
            .overlay { if c.active, open { OpenMark(radius: 18).foregroundStyle(onYellow).padding(3) } }  // it covers the row's own mark
        }
    }

    struct Day: View {
        let c: DayContent

        var body: some View {
            Group {
                if c.selected {
                    VStack(spacing: 0) {
                        Text(c.name).themeFont(15, .heavy, as: .subheadline, limit: 1.2).foregroundStyle(onYellow)
                            .lineLimit(1).minimumScaleFactor(0.5).padding(.horizontal, 6)
                            .frame(maxWidth: .infinity, minHeight: 27, maxHeight: 27).background(yellow)
                        Text(c.number).kerning(-1.5).themeFont(47, .black, as: .largeTitle, limit: 1).monospacedDigit()
                            .lineLimit(1).minimumScaleFactor(0.5).padding(.horizontal, 3)
                            .foregroundStyle(Color(hex: 0x14160F))
                            .frame(maxHeight: .infinity)
                            .overlay(alignment: .bottom) { if c.hasTest { dot(Color(hex: 0xC4281C)).padding(.bottom, 3) } }
                    }
                    .frame(maxWidth: 74).frame(height: 92)
                    .background(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .rotationEffect(.degrees(-2))
                } else {
                    VStack(spacing: 0) {
                        Text(c.letter).themeFont(15, .bold, as: .subheadline, limit: 1.4)
                        Text(c.number).themeFont(27, .black, as: .title1, limit: 1.4).monospacedDigit()
                    }
                    .lineLimit(1).minimumScaleFactor(0.4)
                    // today, while another day is picked
                    .foregroundStyle(c.today ? yellow : .white)
                    .overlay(alignment: .bottom) { if c.hasTest { dot(Color(hex: 0xFF9C93)).offset(y: 11) } }
                }
            }
            .frame(maxWidth: .infinity).frame(height: 92)
        }

        private func dot(_ color: Color) -> some View { Circle().fill(color).frame(width: 8, height: 8) }
    }

    // MARK: Jegyek

    struct Badge: View {
        let c: BadgeContent
        @Environment(\.theme) private var theme
        @Environment(\.dynamicTypeSize) private var type
        @ScaledMetric private var grown = 1.0

        var body: some View {
            let scale = min(grown, c.kind == .grade ? .infinity : type.isAccessibilitySize ? 1.7 : 1.1), size = c.size * scale
            switch c.kind {
            case .hidden: FaceDown(text: c.text, height: size * 1.15)
            case .average: tile(width: size * 1.55, height: size * 1.19, font: 0.44).padding(.vertical, 1)
            case .grade: tile(width: size, height: size, font: 0.54)
            }
        }

        private func tile(width: CGFloat, height: CGFloat, font: CGFloat) -> some View {
            Text(c.text).kerning(-0.3)
                .font(Font(theme.style.face.ui(height * font, .black))).monospacedDigit()
                .minimumScaleFactor(0.4).lineLimit(1)
                .padding(.horizontal, 4)
                .foregroundStyle(c.grade.map(Color.onGrade) ?? theme.style.second)
                .frame(width: width, height: height)
                .background(c.grade.map(Color.grade) ?? theme.style.tile, in: RoundedRectangle(cornerRadius: height * 0.3, style: .continuous))
        }
    }

    /// A grade not revealed yet: a card lying face down, a little askew.
    private struct FaceDown: View {
        let text: String, height: CGFloat
        @Environment(\.theme) private var theme
        /// Dealt one after the other, so that neighbours don't lie alike.
        private static var dealt = 0
        @State private var tilt = 0.0

        var body: some View {
            let corner = height * 0.23
            Text(text).font(Font(theme.style.face.ui(height * 0.48, .black))).foregroundStyle(yellow)
                .frame(width: height * 0.79, height: height)
                .background(theme.style.hero, in: RoundedRectangle(cornerRadius: corner, style: .continuous))
                .overlay { RoundedRectangle(cornerRadius: corner - 3, style: .continuous).strokeBorder(yellow.opacity(0.55), lineWidth: 1.5).padding(3) }
                .padding(.vertical, -2)
                .rotationEffect(.degrees(tilt))
                .onAppear {
                    guard tilt == 0 else { return }
                    tilt = [-5, 4, -3][Self.dealt % 3]
                    Self.dealt += 1
                }
        }
    }

    struct AverageTop: View {
        let c: AverageTopContent
        @Environment(\.theme) private var theme
        @Environment(\.dynamicTypeSize) private var type

        /// Jegyek has the other averages beside its own, a subject's page all its facts in a card under the poster.
        private var subject: Bool { c.counts.isEmpty }

        var body: some View {
            let grade = c.summary.badge.grade, ink = grade.map(Color.onGrade) ?? .primary
            Section {
                poster
                    .foregroundStyle(ink)
                    .environment(\.chartInk, ink)
                    .listRowInsets(EdgeInsets(top: 4, leading: 4, bottom: 20, trailing: 4))
                    .listRowBackground(PosterGround(color: grade.map(Color.grade) ?? theme.style.tile, ink: ink))
                    .listRowSeparator(.hidden)
            }
            .listSectionSpacing(subject ? 14 : 12)
            if !c.counts.isEmpty {
                Section { CountsSlot(counts: c.counts).listRowInsets(EdgeInsets(top: 12, leading: 16, bottom: 14, trailing: 16)) }.listSectionSpacing(12)
            } else if !c.facts.isEmpty {
                Section {
                    ForEach(c.facts) { f in
                        LabeledContent {
                            Text(f.value).themeFont(20, .black, as: .title3).monospacedDigit().foregroundStyle(Color.primary)
                        } label: {
                            Text(f.title)
                            if let d = f.detail { Text(d) }
                        }
                        .listRowInsets(EdgeInsets(top: 10, leading: 18, bottom: 10, trailing: 18))
                        .accessibilityIdentifier(f.id)
                    }
                }
            }
        }

        private var poster: some View {
            VStack(alignment: .leading, spacing: 0) {
                (type > .xLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(alignment: .top, spacing: 8))) {
                    let size: CGFloat = subject ? 138 : 112
                    Text(c.summary.badge.text).kerning(-size / 19).themeFont(size, .black, as: .largeTitle, limit: 1.1).monospacedDigit()
                        .lineLimit(1).minimumScaleFactor(0.5).fixedSize(horizontal: false, vertical: true)
                        .padding(.vertical, -size * 0.14)  // the digits are shorter than their line
                        .padding(.leading, -5)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if !subject && !c.facts.isEmpty {
                        VStack(alignment: .leading, spacing: 7) { ForEach(c.facts) { fact($0) } }
                            .frame(width: type > .xLarge ? nil : c.facts.contains { $0.detail != nil } ? 126 : 112, alignment: .leading)
                    }
                }
                Text([c.summary.title, c.summary.note].compactMap { $0 }.joined(separator: ", ")).themeFont(17, .bold, as: .headline)
                    .padding(.top, subject ? 14 : 9).padding(.bottom, subject ? 16 : 12)
                AverageChart(points: c.points, classAverage: c.classAverage, height: c.points.count < 2 ? 36 : subject ? 168 : 127, grades: c.grades).fontWeight(.semibold)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }

        private func fact(_ f: AverageTopContent.Fact) -> some View {
            VStack(alignment: .leading, spacing: 0) {
                Text(f.title).themeFont(14.5, .semibold, as: .subheadline)
                Text(f.value).kerning(-0.5).themeFont(27, .black, as: .title1, limit: 1.5).monospacedDigit()
                if let d = f.detail { Text(d).themeFont(11, .semibold, as: .caption1).lineLimit(type > .xLarge ? nil : 1).minimumScaleFactor(0.8) }
            }
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier(f.id)
        }
    }

    /// The recap's columns.
    struct Counts: View {
        let counts: [CountContent]
        @Environment(\.theme) private var theme
        @Environment(\.dynamicTypeSize) private var type

        /// A column's height: the most common grade's is 60, one there is none of still a line.
        nonisolated static func height(_ n: Int, most: Int) -> CGFloat { max(4, 60 * CGFloat(n) / CGFloat(max(most, 1))) }

        var body: some View {
            let most = counts.map(\.count).max() ?? 0
            if type.isAccessibilitySize {
                VStack(spacing: 6) {
                    ForEach(counts) { c in
                        HStack { Text(c.name).themeFont(17, .bold, as: .body); Spacer(); number(c) }
                            .foregroundStyle(Color.onGrade(c.grade))
                            .padding(.horizontal, 14).padding(.vertical, 6)
                            .background(Color.grade(c.grade), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    }
                }
            } else {
                HStack(alignment: .bottom, spacing: 8) {
                    ForEach(counts) { c in
                        VStack(spacing: 0) {
                            number(c).lineLimit(1).minimumScaleFactor(0.6)
                            UnevenRoundedRectangle(topLeadingRadius: 9, bottomLeadingRadius: 3, bottomTrailingRadius: 3, topTrailingRadius: 9)
                                .fill(Color.grade(c.grade)).frame(height: Self.height(c.count, most: most)).padding(.top, 1)
                            Text("\(c.grade)").themeFont(19, .black, as: .headline, limit: 1.4)
                                .foregroundStyle(Color.onGrade(c.grade))
                                .frame(maxWidth: .infinity, minHeight: 32)
                                .background(Color.grade(c.grade), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                                .padding(.top, 4)
                                .accessibilityLabel(c.name)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .frame(minHeight: 119, alignment: .bottom)
            }
        }

        private func number(_ c: CountContent) -> some View { Text("\(c.count)").themeFont(17, .black, as: .headline).monospacedDigit() }
    }

    // MARK: Egyebek

    struct Setting: View {
        let title: String, symbol: String
        @ScaledMetric(relativeTo: .headline) private var grown = 36.0
        @Environment(\.dynamicTypeSize) private var type

        /// The drawn ones have their own colour; another's is always the same too.
        nonisolated static func color(_ symbol: String) -> Color {
            let all: [UInt32] = [0x0E5C38, 0x2347D9, 0x3B3A5C, 0xA3195B, 0x8A4B00]
            let hex = switch symbol {
            case "rectangle.grid.1x2", "house": all[0]
            case "rectangle.compress.vertical", "envelope", "gear": all[1]
            case "circle.lefthalf.filled", "eye.slash": all[2]
            case "paintpalette", "paintbrush.pointed", "exclamationmark.bubble": all[3]
            default: all[symbol.unicodeScalars.reduce(0) { $0 + Int($1.value) } % all.count]
            }
            return Color(hex: hex)
        }

        var body: some View {
            let tile = min(grown, 50)
            // above the name at the largest text, which needs the width
            (type.isAccessibilitySize ? AnyLayout.beside(type) : AnyLayout(HStackLayout(spacing: 13))) {
                Image(systemName: symbol).font(.system(size: tile / 2)).foregroundStyle(.white)
                    .frame(width: tile, height: tile)
                    .background(Self.color(symbol), in: RoundedRectangle(cornerRadius: tile / 3, style: .continuous))
                // the list's own font (`ThemeStyle.row`), which doesn't follow a smaller size by itself
                RowTitle(title) { $0.themeFont(17, .semibold, limit: ThemeStyle.nameLimit) }.alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
            }
        }
    }
}
