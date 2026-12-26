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
        var personaColor = RecapColor.green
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
        if picture != .top { (c.emoji, c.persona, c.personaColor) = (r.persona.emoji, r.persona.name, r.persona.color) }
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
        VStack(alignment: .leading, spacing: 14) {
            switch content.picture {
            case .persona: persona
            case .top: top
            case .summary: RecapFinaleBoard(content: content, title: "A tanévem", big: true)
            }
            Spacer(minLength: 0)
            Text("Firka").font(Font(ThemeFont.expanded.ui(17, .heavy)))
        }
        .padding(.horizontal, 26).padding(.top, 38).padding(.bottom, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .foregroundStyle(.white)
        .multilineTextAlignment(.leading)
        .background { color.fill }
        .environment(\.colorScheme, .light)
        .environment(\.dynamicTypeSize, .large)
    }

    private var color: RecapColor {
        switch content.picture {
        case .persona: content.personaColor
        case .top: RecapPage.top.color
        case .summary: RecapPage.summary.color
        }
    }

    @ViewBuilder private var persona: some View {
        RecapFinaleHeader(name: content.firstName, year: content.schoolYear, title: "A tanévem")
        Spacer(minLength: 0)
        RecapFinaleFace(emoji: content.emoji ?? "", name: content.persona ?? "", text: content.personaText, label: "Ilyen diák voltam idén")
    }

    @ViewBuilder private var top: some View {
        RecapFinaleHeader(name: content.firstName, year: content.schoolYear, title: "A tanévem")
        Text("Top \(content.rows.count) tárgyam").font(.recapTitle)
        if let first = content.rows.first {
            VStack(alignment: .leading, spacing: 0) {
                RecapName(first.subject, size: 72)
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(first.shown).font(.recapHero(110)).monospacedDigit().fixedSize().foregroundStyle(Plakat.yellow)
                    if let note = first.note { Text(note).font(.recapTitle) }
                }
                .padding(.vertical, -16)
            }
        }
        VStack(spacing: 0) {
            ForEach(Array(content.rows.enumerated().dropFirst()), id: \.offset) { i, row in
                Rectangle().fill(.white.opacity(0.3)).frame(height: 1)
                HStack(spacing: 10) {
                    Text("\(i + 1).").monospacedDigit()
                    Text(row.subject).lineLimit(1).minimumScaleFactor(0.6).frame(maxWidth: .infinity, alignment: .leading)
                    Text(row.shown).monospacedDigit()
                }
                .font(.system(size: 18, weight: .bold))
                .frame(height: 36)
            }
        }
    }
}

/// The first name as large as it can be, the school year beside it. `title`: in place of a missing name.
struct RecapFinaleHeader: View {
    let name: String
    let year: String
    let title: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(name.isEmpty ? title : name).font(.recapHero(58)).lineLimit(1).minimumScaleFactor(0.2)
            Text(year).font(.recapHero(58)).foregroundStyle(Plakat.yellow).fixedSize()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: 58)
        .dynamicTypeSize(.large)
    }
}

/// The year's figures, on the summary page and on its picture; the picture's holds the final grades too.
struct RecapFinaleBoard: View {
    let content: RecapShare.Content
    let title: String
    var on = true
    /// On the picture, which has more room than a page with its buttons.
    var big = false
    /// A small phone's.
    var compact = false
    @Environment(\.dynamicTypeSize) private var typeSize

    private var name: CGFloat { tight ? 28 : big ? 52 : compact ? 32 : 42 }
    /// With many final grades on it everything else makes room for them.
    private var tight: Bool { content.rows.count > 5 }

    var body: some View {
        let small = !content.rows.isEmpty, across = typeSize.isAccessibilitySize ? 1 : small ? 4 : 2
        VStack(alignment: .leading, spacing: tight ? 6 : compact ? 8 : 12) {
            RecapFinaleHeader(name: content.firstName, year: content.schoolYear, title: title)
            persona.fades(on, after: 0.2)
            if let best = content.best {
                rule
                VStack(alignment: .leading, spacing: 0) {
                    if !tight { Text("Legjobb tárgy").font(.system(.subheadline, weight: .semibold)) }
                    RecapName(best, size: name, broken: !tight)
                }
                .fades(on, after: 0.35)
            }
            rule
            ForEach(Array(stride(from: 0, to: content.facts.count, by: across)), id: \.self) { from in
                HStack(alignment: .top, spacing: 12) {
                    ForEach(from..<min(from + across, content.facts.count), id: \.self) { i in
                        fact(content.facts[i], small: small).fades(on, after: 0.5 + 0.1 * Double(i))
                    }
                }
            }
            if small { RecapFinaleGrades(rows: content.rows, average: content.reportAverage) }
        }
    }

    private var rule: some View { Rectangle().fill(.white.opacity(0.3)).frame(height: 1) }

    private var persona: some View {
        // a year with little to tell: the personality fills the picture
        let alone = big && content.best == nil && !tight
        let layout = typeSize.isAccessibilitySize || alone ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            Text(content.emoji ?? "").font(.system(size: tight ? 32 : alone ? 120 : big ? 72 : 52))
            RecapName(content.persona ?? "", size: name, broken: !tight)
        }
    }

    private func fact(_ f: RecapShare.Content.Fact, small: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            RecapCounter(value: f.value, decimals: f.decimals, on: on).font(.recapHero(small ? 30 : compact ? 44 : 62)).foregroundStyle(Plakat.yellow)
                .lineLimit(1).minimumScaleFactor(0.5).padding(.vertical, small ? -2 : -7)
            Text(f.label).font(.system(small ? .caption2 : .subheadline, weight: .semibold)).lineLimit(small ? 2 : nil).minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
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
            .font(.system(size: 17, weight: .black))
            HStack(alignment: .top, spacing: 12) {
                ForEach(0..<columns, id: \.self) { column in
                    VStack(spacing: 2) {
                        ForEach(column * half..<min((column + 1) * half, rows.count), id: \.self) { line(rows[$0], narrow: columns == 2) }
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .foregroundStyle(Color(hex: 0x14160F))
        .padding(10)
        .background(.white, in: .rect(cornerRadius: 12))
    }

    private func line(_ row: RecapShare.Content.Row, narrow: Bool) -> some View {
        HStack(spacing: 5) {
            Text(row.subject).font(.system(size: narrow ? 10 : 15, weight: .bold)).lineLimit(2).minimumScaleFactor(0.6)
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
                Text(shown).font(.system(size: size * 0.68, weight: .black)).foregroundStyle(Color.onGrade(level))
                    .frame(width: size, height: size)
                    .background(Color.grade(level), in: .rect(cornerRadius: size * 0.3))
            } else {
                Text(shown).font(.system(size: size * 0.42, weight: .bold)).foregroundStyle(Color(hex: 0x1F2937))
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
        VStack(alignment: .leading, spacing: small ? 6 : 10) {
            if let label { Text(label).font(.system(.headline)) }
            Text(emoji).font(.system(size: small ? 84 : 130))
            Text(name).font(.recapHero(small ? 52 : 68)).setSolid().minimumScaleFactor(0.5)
                .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                .fixedSize(horizontal: false, vertical: true)
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)  // "Témazáró-terminátor" would break inside its words
            if let text { Text(text).padding(.top, small ? 2 : 6).font(.recapBody).fixedSize(horizontal: false, vertical: true) }
        }
    }
}

private extension View {
    func fades(_ on: Bool, after: Double) -> some View { opacity(on ? 1 : 0).enters(on, after: after) }
}
