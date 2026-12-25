import SwiftUI

/// The pictures a student sends to friends.
enum RecapShare {
    enum Picture: String, CaseIterable, Identifiable {
        case persona, top, summary
        var id: String { rawValue }
    }

    /// All a picture shows: it is drawn from this alone, never from the recap.
    struct Content: Equatable {
        struct Fact: Equatable {
            var value: Double, decimals = 0, label: String
            var text: String { "\(decimals == 2 ? value.hu2 : "\(Int(value))") \(label)" }
        }
        struct Row: Equatable { var subject: String; var shown: String; var level: Int?; var note: String? }

        var picture: Picture
        var firstName: String
        var schoolYear: String
        var emoji: String?
        var persona: String?
        var personaText: String?
        var personaGradient = RecapGradient.gold
        var best: String?
        var facts: [Fact] = []
        /// The top subjects with their averages, or on the summary the final grades.
        var rows: [Row] = []
        var reportAverage: Double?
    }

    /// Those with something to show: the top subjects when the story had a page for them.
    static func pictures(_ r: YearRecap) -> [Picture] { Picture.allCases.filter { $0 != .top || r.pages.contains(.top) } }

    /// What goes on a picture. Never there: anything of the absences, the class average and the duel. `grades`: the student's
    /// switch, for the summary's final grades and overall average.
    static func content(_ picture: Picture, of r: YearRecap, grades: Bool) -> Content {
        // KRÉTA's names: the student's own ("Matek Kati nénivel") may name a teacher
        let name = { (s: Subject) in s.raw.capitalizedFirst }
        var c = Content(picture: picture, firstName: r.firstName, schoolYear: r.schoolYear)
        if picture != .top { (c.emoji, c.persona, c.personaGradient) = (r.persona.emoji, r.persona.name, r.persona.gradient) }
        switch picture {
        case .persona: c.personaText = text(r.persona)
        case .top:
            c.rows = r.top.map { .init(subject: name($0.subject), shown: $0.average.hu2, note: $0.fives > 0 ? "\($0.fives) ötös" : nil) }
        case .summary:
            c.best = r.top.first.map { name($0.subject) }
            c.facts = facts(r, average: grades)
            if grades {
                c.rows = r.reportCard.map { .init(subject: name($0.subject), shown: shown($0), level: $0.level) }
                c.reportAverage = r.reportAverage
            }
        }
        return c
    }

    /// The first four there are.
    private static func facts(_ r: YearRecap, average: Bool) -> [Content.Fact] {
        let count = { (n: Int, label: String) in n > 0 ? Content.Fact(value: Double(n), label: label) : nil }
        return Array([
            count(r.gradeCount, "jegy"),
            average ? r.average.map { .init(value: $0, decimals: 2, label: "átlag") } : nil,
            count(r.streak?.length ?? 0, "ötös egymás után"),
            count(r.homeworkCount, "házi feladat"),
            count(r.testCount, "dolgozat"),
            count(r.reportCard.count, "tantárgy"),
        ].compactMap { $0 }.prefix(4))
    }

    /// The personality's text, unless it speaks of absences or of the class average: then the name says it all.
    static func text(_ p: Persona) -> String? { [.furniture, .ghost, .late, .lifter].contains(p) ? nil : p.text }

    /// A text in place of a grade can be a teacher's own words, or an exemption: only the usual ones go out.
    private static func shown(_ f: YearRecap.Final) -> String {
        let usual = ["kiválóan megfelelt", "jól megfelelt", "megfelelt", "példás", "jó", "változó", "hanyag", "rossz"]
        return f.level != nil || usual.contains(f.shown.lowercased()) ? f.shown : "szöveges"
    }

    /// The content in one sentence, as VoiceOver reads it.
    static func spoken(_ c: Content) -> String {
        var parts = [[c.firstName, c.schoolYear].filter { !$0.isEmpty }.joined(separator: ", ")]
        if let persona = c.persona { parts.append("Diákszemélyiség: \(persona)") }
        if let text = c.personaText { parts.append(text) }
        if let best = c.best { parts.append("Legjobb tárgy: \(best)") }
        if !c.facts.isEmpty { parts.append(c.facts.map(\.text).joined(separator: ", ")) }
        if !c.rows.isEmpty { parts.append(c.rows.map { "\($0.subject): \($0.shown)" }.joined(separator: ", ")) }
        if let average = c.reportAverage { parts.append("A bizonyítvány átlaga \(average.hu2)") }
        return parts.map { $0.hasSuffix(".") ? $0 : $0 + "." }.joined(separator: " ")
    }

    /// 1080 × 1920, whatever the phone, its text size or its mode.
    @MainActor static func image(_ c: Content) -> UIImage? {
        let renderer = ImageRenderer(content: RecapFinalePicture(content: c).frame(width: 360, height: 640))
        (renderer.scale, renderer.isOpaque) = (3, true)
        return renderer.cgImage.map { UIImage(cgImage: $0) }
    }
}

// MARK: - The pictures

/// A picture, laid out on 360 × 640 points. The outer 30 points stay calm: apps lay their own buttons over a story there.
struct RecapFinalePicture: View {
    let content: RecapShare.Content

    var body: some View {
        VStack(spacing: 14) {
            switch content.picture {
            case .persona: persona
            case .top: top
            case .summary: RecapFinaleBoard(content: content, title: "A tanévem", big: true)
            }
            Text("Firka").font(.system(size: 17, weight: .black, design: .rounded))
        }
        .padding(.horizontal, 26).padding(.top, 38).padding(.bottom, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(.white)
        .multilineTextAlignment(.center)
        .background {
            gradient.fill
            RecapFinaleRays().fill(.black.opacity(0.13))
        }
        .clipped()
        .environment(\.colorScheme, .light)
        .environment(\.dynamicTypeSize, .large)
    }

    private var gradient: RecapGradient {
        switch content.picture {
        case .persona: content.personaGradient
        case .top: RecapPage.top.gradient
        case .summary: RecapPage.summary.gradient
        }
    }

    private var persona: some View {
        VStack(spacing: 18) {
            RecapFinaleHeader(name: content.firstName, year: content.schoolYear, title: "A tanévem")
            RecapFinaleFace(emoji: content.emoji ?? "", name: content.persona ?? "", text: content.personaText, label: "Ilyen diák voltam idén")
                .modifier(RecapFinaleCardShape(gradient: content.personaGradient))
                .rotationEffect(.degrees(-2.5))
                .background { RecapFinaleConfetti(seconds: 1.15).padding(-30) }
                .padding(.vertical, 6)
        }
    }

    private var top: some View {
        VStack(spacing: 8) {
            RecapFinaleHeader(name: content.firstName, year: content.schoolYear, title: "A tanévem")
            Text("Top \(content.rows.count) tárgyam").font(.system(size: 26, weight: .heavy, design: .rounded))
            ForEach(Array(content.rows.enumerated()), id: \.offset) { i, row in
                if i == 0 {
                    VStack(spacing: 0) {
                        Text("👑").font(.system(size: 34))
                        Text(row.subject).font(.system(size: 40, weight: .black, design: .rounded)).lineLimit(3).minimumScaleFactor(0.5)
                        Text(row.shown).font(.system(size: 66, weight: .black, design: .rounded)).monospacedDigit()
                        if let note = row.note { Text(note).font(.system(size: 20, weight: .bold, design: .rounded)) }
                    }
                    .modifier(RecapFinaleTile.Look(color: 0))
                } else {
                    HStack(spacing: 10) {
                        Text("\(i + 1).").monospacedDigit()
                        Text(row.subject).lineLimit(2).minimumScaleFactor(0.6).frame(maxWidth: .infinity, alignment: .leading)
                        Text(row.shown).monospacedDigit()
                    }
                    .font(.system(size: 18, weight: .heavy, design: .rounded))
                    .multilineTextAlignment(.leading)
                    .frame(height: 28)
                    .modifier(RecapFinaleTile.Look(color: i, fills: false))
                    .padding(.horizontal, CGFloat(i) * 5)
                }
            }
        }
    }
}

/// The first name as large as it can be, the school year stuck beside it. `title`: in place of a missing name.
struct RecapFinaleHeader: View {
    let name: String
    let year: String
    let title: String
    var on = true

    var body: some View {
        HStack(spacing: 12) {
            Text(name.isEmpty ? title : name).font(.system(size: 54, weight: .black, design: .rounded)).lineLimit(1).minimumScaleFactor(0.2)
            Text(year).font(.system(size: 20, weight: .black, design: .rounded)).fixedSize()
                .foregroundStyle(RecapFinaleTile.ink)
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(Color(hex: 0xBEF264), in: .rect(cornerRadius: 10))
                .rotationEffect(.degrees(on ? 5 : -40)).scaleEffect(on ? 1 : 0.1).recapFinale(on, after: 0.3)
        }
        .frame(height: 58)
    }
}

/// The year in tiles, on the summary page and on its picture; the picture's holds the final grades too.
struct RecapFinaleBoard: View {
    let content: RecapShare.Content
    let title: String
    var on = true
    /// On the picture, which has more room than a page with its buttons.
    var big = false
    @Environment(\.dynamicTypeSize) private var typeSize

    /// With many final grades on it everything else makes room for them.
    private var tight: Bool { content.rows.count > 5 }

    var body: some View {
        VStack(spacing: 8) {
            RecapFinaleHeader(name: content.firstName, year: content.schoolYear, title: title, on: on)
            personaTile.pops(on, after: 0.35)
            if let best = content.best { bestTile(best).pops(on, after: 0.55) }
            let small = !content.rows.isEmpty, across = typeSize.isAccessibilitySize ? 1 : small ? 4 : 2
            ForEach(Array(stride(from: 0, to: content.facts.count, by: across)), id: \.self) { from in
                HStack(spacing: 8) {
                    ForEach(from..<min(from + across, content.facts.count), id: \.self) { i in
                        RecapFinaleTile(fact: content.facts[i], color: i, small: small, on: on).pops(on, after: 0.75 + 0.15 * Double(i))
                    }
                }
                .fixedSize(horizontal: false, vertical: small)
            }
            if small { RecapFinaleGrades(rows: content.rows, average: content.reportAverage) }
        }
    }

    private var personaTile: some View {
        // a year with little to tell: the personality fills the picture
        let alone = big && content.best == nil, large = typeSize.isAccessibilitySize || alone
        let layout = large ? AnyLayout(VStackLayout(spacing: 4)) : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            Text(content.emoji ?? "").font(.system(size: tight ? 32 : alone ? 120 : big ? 72 : 48))
            VStack(alignment: large ? .center : .leading, spacing: 0) {
                if !tight { Text("Diákszemélyiség").font(.system(.footnote, design: .rounded, weight: .bold)).minimumScaleFactor(0.5) }
                Text(content.persona ?? "").font(.system(tight ? .title3 : big ? .largeTitle : .title2, design: .rounded, weight: .black))
                    .lineLimit(large ? nil : 2).minimumScaleFactor(0.5)
            }
            .multilineTextAlignment(large ? .center : .leading)
            .frame(maxWidth: .infinity, alignment: large ? .center : .leading)
        }
        .padding(.horizontal, 14).padding(.vertical, tight ? 5 : 8)
        .frame(maxHeight: .infinity)
        .background(content.personaGradient.fill, in: .rect(cornerRadius: 18))
        .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(.white, lineWidth: 3) }
    }

    private func bestTile(_ best: String) -> some View {
        VStack(spacing: 0) {
            Text("Legjobb tárgy").font(.system(tight ? .caption2 : .footnote, design: .rounded, weight: .bold))
            Text(best).font(.system(tight ? .headline : big ? .title : .title2, design: .rounded, weight: .black))
                .lineLimit(typeSize.isAccessibilitySize ? nil : tight ? 1 : 2).minimumScaleFactor(0.6)
        }
        .modifier(RecapFinaleTile.Look(color: 4))
    }
}

/// One number of the year on a bright shape.
struct RecapFinaleTile: View {
    let fact: RecapShare.Content.Fact
    let color: Int
    var small = false
    var on = true
    @Environment(\.dynamicTypeSize) private var typeSize
    static let ink = Color(hex: 0x1A2E05)

    var body: some View {
        VStack(spacing: 0) {
            RecapCounter(value: fact.value, decimals: fact.decimals, on: on)
                .font(.system(size: small ? 22 : typeSize.isAccessibilitySize ? 72 : 42, weight: .black, design: .rounded)).lineLimit(1).minimumScaleFactor(0.5)
            Text(fact.label).font(.system(small ? .caption2 : .subheadline, design: .rounded, weight: .bold))
                .lineLimit(small ? 2 : nil).minimumScaleFactor(0.6)
        }
        .modifier(Look(color: color, margin: small ? 4 : 10))
    }

    /// Dark text on one of five light colours (at least 8 : 1).
    struct Look: ViewModifier {
        let color: Int
        var fills = true
        var margin: CGFloat = 10
        func body(content: Content) -> some View {
            content.foregroundStyle(RecapFinaleTile.ink)
                .padding(.horizontal, margin).padding(.vertical, 5)
                .frame(maxWidth: .infinity, maxHeight: fills ? .infinity : nil)
                .background(Color(hex: [0xFDE047, 0xF9A8D4, 0x7DD3FC, 0xFDBA74, 0xFFFFFF][color % 5]), in: .rect(cornerRadius: 18))
        }
    }
}

/// The final grades on the summary's picture: in two columns when they are many.
private struct RecapFinaleGrades: View {
    let rows: [RecapShare.Content.Row]
    let average: Double?

    var body: some View {
        let columns = rows.count > 10 ? 2 : 1, half = (rows.count + columns - 1) / columns
        VStack(spacing: 5) {
            HStack {
                Text("Bizonyítvány")
                Spacer()
                if let average { Text(average.hu2).monospacedDigit() }
            }
            .font(.system(size: 17, weight: .black, design: .rounded))
            HStack(alignment: .top, spacing: 12) {
                ForEach(0..<columns, id: \.self) { column in
                    VStack(spacing: 2) {
                        ForEach(column * half..<min((column + 1) * half, rows.count), id: \.self) { line(rows[$0], narrow: columns == 2) }
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .modifier(RecapFinaleTile.Look(color: 4, fills: false))
    }

    private func line(_ row: RecapShare.Content.Row, narrow: Bool) -> some View {
        HStack(spacing: 5) {
            Text(row.subject).font(.system(size: narrow ? 10 : 15, weight: .bold, design: .rounded)).lineLimit(2).minimumScaleFactor(0.6)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            RecapFinaleGrade(shown: row.shown, level: row.level, size: narrow ? 20 : 24)
        }
        .frame(minHeight: narrow ? 20 : 24, maxHeight: 26)
    }
}

/// A final grade on its own colour, or its text on a grey shape.
struct RecapFinaleGrade: View {
    let shown: String
    let level: Int?
    let size: CGFloat

    var body: some View {
        Group {
            if let level {
                Text(shown).font(.system(size: size * 0.68, weight: .black, design: .rounded)).foregroundStyle(Color.onGrade(level))
                    .frame(width: size, height: size)
                    .background(Color.grade(level), in: .rect(cornerRadius: size * 0.3))
            } else {
                Text(shown).font(.system(size: size * 0.42, weight: .bold, design: .rounded)).foregroundStyle(Color(hex: 0x1F2937))
                    .lineLimit(2).minimumScaleFactor(0.7)
                    .padding(.horizontal, 5).frame(maxWidth: size * 3.1, minHeight: size)
                    .background(Color(hex: 0xE5E7EB), in: .rect(cornerRadius: size * 0.3))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .environment(\.colorScheme, .light)
    }
}

// MARK: - What the pages share with them

/// The personality on the front of its card.
struct RecapFinaleFace: View {
    let emoji: String
    let name: String
    let text: String?
    var label: String?
    /// A small phone's.
    var small = false
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(spacing: small ? 8 : 12) {
            if let label { Text(label).font(.system(.headline, design: .rounded, weight: .bold)) }
            Text(emoji).font(.system(size: small ? 60 : text == nil ? 130 : 96))
                .padding(small ? 12 : 20)
                .background { Circle().fill(.white) }
                .rotationEffect(.degrees(5))
            Text(name).font(.system(.largeTitle, design: .rounded, weight: .black)).minimumScaleFactor(0.6)
                .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                .fixedSize(horizontal: false, vertical: true)
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)  // "Témazáró-terminátor" would break inside its words
            if let text { Text(text).font(.recapBody).fixedSize(horizontal: false, vertical: true) }
        }
        .padding(.horizontal, 16).padding(.vertical, small ? 10 : 18)
    }
}

/// A trading card: a white edge around its colours.
struct RecapFinaleCardShape: ViewModifier {
    let gradient: RecapGradient
    func body(content: Content) -> some View {
        content.frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { gradient.fill }
            .clipShape(.rect(cornerRadius: 24))
            .padding(8)
            .background(.white, in: .rect(cornerRadius: 32))
            .compositingGroup()
            .shadow(color: .black.opacity(0.35), radius: 14, y: 8)
    }
}

/// A burst of rays from the middle.
struct RecapFinaleRays: Shape {
    nonisolated func path(in rect: CGRect) -> Path {
        var path = Path()
        let center = CGPoint(x: rect.midX, y: rect.midY), r = hypot(rect.width, rect.height) / 2, count = 14
        for i in 0..<count {
            let from = Double(i) * 2 * .pi / Double(count), to = from + .pi / Double(count)
            path.move(to: center)
            for angle in [from, to] { path.addLine(to: CGPoint(x: center.x + cos(angle) * r, y: center.y + sin(angle) * r)) }
            path.closeSubpath()
        }
        return path
    }
}

/// The confetti as it stands `seconds` after its start; it has faded at `RecapFinaleConfetti.length`.
struct RecapFinaleConfetti: View {
    let seconds: Double
    static let length = 3.0

    var body: some View {
        Canvas { context, size in
            let colors: [UInt32] = [0xFDE047, 0xF9A8D4, 0x7DD3FC, 0xBEF264, 0xFDBA74, 0xFFFFFF]
            for i in 0..<90 {
                // three numbers of its own per piece, the same ones every frame
                let a = Self.random(i), b = Self.random(i + 500), c = Self.random(i + 1000)
                let y = (-0.55 * b - 0.05 + seconds * (0.38 + 0.25 * c) + 0.05 * seconds * seconds) * size.height
                guard y > -20, y < size.height + 20 else { continue }
                var piece = context
                piece.opacity = min(1, max(0, (Self.length - seconds) / 0.6))
                piece.translateBy(x: a * size.width + sin(seconds * 2.5 + c * 6) * 14, y: y)
                piece.rotate(by: .radians(b * 6 + seconds * (c * 8 - 4)))
                piece.scaleBy(x: 1, y: cos(seconds * 6 * (0.5 + a) + b * 6))  // tumbling
                piece.fill(Path(roundedRect: CGRect(x: -5, y: -7, width: 9, height: 14), cornerRadius: 2), with: .color(Color(hex: colors[i % colors.count])))
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private static func random(_ i: Int) -> Double {
        let x = sin(Double(i) * 12.9898 + 4.1) * 43758.5453
        return x - x.rounded(.down)
    }
}

extension View {
    /// Moves to its place `after` seconds once `on`; back at once.
    func recapFinale(_ on: Bool, after: Double, _ animation: Animation = .spring(duration: 0.5, bounce: 0.3)) -> some View {
        self.animation(on ? animation.delay(after) : nil, value: on)
    }

    fileprivate func pops(_ on: Bool, after: Double) -> some View {
        scaleEffect(on ? 1 : 0.4).opacity(on ? 1 : 0).recapFinale(on, after: after)
    }
}
