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
        if picture != .top { (c.emoji, c.persona) = (r.persona.emoji, r.persona.name) }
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

/// A picture, laid out on 360 × 640 points, always on the dark ground. The outer 30 points stay calm: apps lay their own buttons
/// over a story there.
struct RecapFinalePicture: View {
    let content: RecapShare.Content

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            switch content.picture {
            case .persona:
                title("Ilyen diák voltam idén")
                Spacer(minLength: 0)
                RecapFinaleFace(emoji: content.emoji ?? "", name: content.persona ?? "", text: content.personaText).frame(maxWidth: .infinity)
            case .top: top
            case .summary:
                title("Ez volt a tanévem")
                Spacer(minLength: 0)
                RecapFinaleBoard(content: content).padding(content.rows.isEmpty ? 20 : 14).modifier(RecapCardGround())
            }
            Spacer(minLength: 0)
            HStack {
                Text([content.firstName, content.schoolYear].filter { !$0.isEmpty }.joined(separator: ", ")).font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(RecapLook.soft).lineLimit(1).minimumScaleFactor(0.5)
                Spacer()
                Text("Firka").font(.recap(17))
            }
        }
        .padding(.horizontal, 28).padding(.top, 40).padding(.bottom, 26)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .foregroundStyle(RecapLook.fg)
        .background { RecapGround() }
        .environment(\.colorScheme, .dark)
        .environment(\.dynamicTypeSize, .large)
    }

    private func title(_ text: String) -> some View { Text(text).font(.recap(27)).tracking(-0.6).lineLimit(2).minimumScaleFactor(0.6) }

    @ViewBuilder private var top: some View {
        title("A legjobb tárgyaim")
        Spacer(minLength: 0)
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(content.rows.enumerated()), id: \.offset) { i, row in
                let grade = Double(row.shown.replacingOccurrences(of: ",", with: ".")).map { Rounding().grade($0) }
                if i > 0 { Rectangle().fill(RecapLook.rail).frame(height: 1) }
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(row.subject).font(i == 0 ? .recap(24) : .system(size: 18, weight: .semibold)).lineLimit(2).minimumScaleFactor(0.5)
                        if i == 0, let note = row.note { Text(note).font(.system(size: 16, weight: .medium)).foregroundStyle(RecapLook.soft) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    RecapPill(text: row.shown, grade: grade, size: i == 0 ? 27 : 17).fixedSize()
                }
                .padding(.vertical, i == 0 ? 18 : 13)
            }
        }
    }
}

/// The year's figures, on the summary page and on its picture; the picture's holds the final grades too.
struct RecapFinaleBoard: View {
    let content: RecapShare.Content
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.recapSmall) private var small

    var body: some View {
        // with the final grades on it everything else makes room for them
        let tight = !content.rows.isEmpty, across = typeSize.isAccessibilitySize ? 1 : tight ? 4 : 2
        VStack(alignment: .leading, spacing: tight || small ? 9 : 15) {
            HStack(spacing: 14) {
                Text(content.emoji ?? "").font(.system(size: tight || small ? 34 : 54))
                VStack(alignment: .leading, spacing: 3) {
                    Text(content.persona ?? "").font(.recap(tight || small ? 18 : 23)).tracking(-0.5).lineLimit(typeSize.isAccessibilitySize ? nil : 2).minimumScaleFactor(0.5)
                    if let best = content.best {
                        Text("Legjobb tárgy: \(best)").font(.system(tight ? .caption : .subheadline, weight: .medium)).foregroundStyle(RecapLook.soft).lineLimit(2).minimumScaleFactor(0.7)
                    }
                }
            }
            Rectangle().fill(RecapLook.rail).frame(height: 1)
            ForEach(Array(stride(from: 0, to: content.facts.count, by: across)), id: \.self) { from in
                HStack(alignment: .top, spacing: 12) {
                    ForEach(from..<min(from + across, content.facts.count), id: \.self) { fact(content.facts[$0], small: tight) }
                }
            }
            if tight {
                Rectangle().fill(RecapLook.rail).frame(height: 1)
                RecapFinaleGrades(rows: content.rows, average: content.reportAverage)
            }
        }
    }

    private func fact(_ f: RecapShare.Content.Fact, small: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(f.decimals == 2 ? f.value.hu2 : "\(Int(f.value))").font(.recap(small ? 19 : self.small ? 25 : 34)).tracking(small ? -0.6 : -1.4).lineLimit(1).minimumScaleFactor(0.5)
            Text(f.label).font(.system(small ? .caption2 : .subheadline, weight: .medium)).foregroundStyle(RecapLook.soft).lineLimit(small ? 2 : nil).minimumScaleFactor(0.6)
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
                if let average { Text(average.hu2) }
            }
            .font(.recap(16))
            HStack(alignment: .top, spacing: 12) {
                ForEach(0..<columns, id: \.self) { column in
                    VStack(spacing: 3) {
                        ForEach(column * half..<min((column + 1) * half, rows.count), id: \.self) { i in
                            HStack(spacing: 5) {
                                Text(rows[i].subject).font(.system(size: columns == 2 ? 10 : 14, weight: .semibold)).lineLimit(columns == 2 ? 2 : 1).minimumScaleFactor(0.6)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                RecapPill(text: rows[i].shown, grade: rows[i].level, size: columns == 2 ? 10 : 13).frame(maxWidth: columns == 2 ? 62 : 150, alignment: .trailing)
                            }
                            .frame(height: columns == 2 ? 22 : 25)
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
    }
}

/// The personality, on its card and on its picture.
struct RecapFinaleFace: View {
    let emoji: String
    let name: String
    let text: String?
    /// On the page, whose card has less room.
    var small = false
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(spacing: small ? 9 : 14) {
            Text(emoji).font(.system(size: small ? 84 : 150)).lineLimit(1)
            Text(name).font(.recap(small ? 28 : 33)).tracking(-0.8).minimumScaleFactor(0.5).lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                .fixedSize(horizontal: false, vertical: true)
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)  // "Témazáró-terminátor" would break inside its words
            if let text { Text(text).font(.system(.body, weight: .medium)).foregroundStyle(RecapLook.soft).fixedSize(horizontal: false, vertical: true) }
        }
        .multilineTextAlignment(.center)
    }
}
