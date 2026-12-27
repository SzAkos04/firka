import SwiftUI

/// The pictures a student sends to friends.
enum RecapShare {
    enum Picture: String, CaseIterable, Identifiable {
        case summary, persona, top
        var id: String { rawValue }
    }

    /// All a picture shows: it is drawn from this alone, never from the recap.
    struct Content: Equatable {
        struct Fact: Equatable {
            var value: Double, decimals = 0, label: String
            var text: String { "\(decimals == 2 ? value.hu2 : "\(Int(value))") \(label)" }
        }
        struct Row: Equatable { var subject: String; var shown: String; var level: Int?; var note: String?; var emoji = ""; var value: Double? }
        /// The best day (1 = Sunday), and every day's fives, Monday first.
        struct Week: Equatable {
            var best: Int, fives: [Int]
            var day: String { Calendar.hu.weekdaySymbols[best - 1] }
        }

        var picture: Picture
        var firstName: String
        var schoolYear: String
        var emoji: String?
        var persona: String?
        var personaText: String?
        var best: String?
        var bestEmoji: String?
        var facts: [Fact] = []
        /// The top subjects with their averages, or on the summary the final grades.
        var rows: [Row] = []
        var reportAverage: Double?
        /// Fives in a row.
        var streak = 0
        var week: Week?
        /// How many 1-es, …, 5-ös; empty: not told.
        var counts: [Int] = []
    }

    /// Those with something to show: the top subjects when the story had a page for them.
    static func pictures(_ r: YearRecap) -> [Picture] { Picture.allCases.filter { $0 != .top || r.pages.contains(.top) } }

    /// What goes on a picture. Never there: anything of the absences, the class average and the duel. `grades`: the student's
    /// switch, for the summary's final grades and overall average.
    static func content(_ picture: Picture, of r: YearRecap, grades: Bool) -> Content {
        // KRÉTA's names: the student's own ("Matek Kati nénivel") may name a teacher
        let name = { (s: Subject) in s.raw.capitalizedFirst }
        var c = Content(picture: picture, firstName: r.firstName, schoolYear: r.schoolYear)
        if picture != .top {
            (c.emoji, c.persona) = (r.persona.emoji, r.persona.name)
            (c.best, c.bestEmoji) = (r.top.first.map { name($0.subject) }, r.top.first.map { RecapCopy.emoji($0.subject) })
        }
        switch picture {
        case .persona:
            c.personaText = text(r.persona)
            c.facts = facts([(r.gradeCount, "jegy"), (r.counts.last ?? 0, "ötös"), (r.streak?.length ?? 0, "ötös egymás után"), (r.subjectCount, "tantárgy")])
        case .top:
            c.rows = r.top.map { .init(subject: name($0.subject), shown: $0.average.hu2, note: $0.fives > 0 ? "\($0.fives) ötös" : nil, emoji: RecapCopy.emoji($0.subject), value: $0.average) }
        case .summary:
            if grades {
                let average = r.average.map { Content.Fact(value: $0, decimals: 2, label: "átlag") }
                c.facts = facts([(r.gradeCount, "jegy"), (r.streak?.length ?? 0, "ötös egymás után"), (r.homeworkCount, "házi feladat"), (r.testCount, "dolgozat"),
                                 (r.subjectCount, "tantárgy")], most: average == nil ? 4 : 3)
                if let average { c.facts.insert(average, at: min(1, c.facts.count)) }
                c.counts = r.gradeCount > 0 ? r.counts : []
                c.rows = r.reportCard.map { .init(subject: name($0.subject), shown: shown($0), level: $0.level) }
                c.reportAverage = r.reportAverage
            } else {
                c.facts = facts([(r.gradeCount, "jegy"), (r.counts.last ?? 0, "ötös"), (r.homeworkCount, "házi feladat"), (r.testCount, "dolgozat"), (r.subjectCount, "tantárgy")])
                c.streak = r.streak?.length ?? 0
                c.week = r.rhythm.map { .init(best: $0.weekday, fives: $0.week) }
            }
        }
        return c
    }

    /// The first `most` there are.
    private static func facts(_ all: [(count: Int, label: String)], most: Int = 3) -> [Content.Fact] {
        all.filter { $0.count > 0 }.prefix(most).map { .init(value: Double($0.count), label: $0.label) }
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
        if c.streak > 0 { parts.append("\(c.streak) ötös egymás után") }
        if let week = c.week { parts.append("A legtöbb ötös napja: \(week.day)") }
        if !c.counts.isEmpty { parts.append(c.counts.enumerated().map { "\($1) darab \($0 + 1)-es" }.reversed().joined(separator: ", ").replacingOccurrences(of: "5-es", with: "5-ös").replacingOccurrences(of: "3-es", with: "3-as")) }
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

/// A picture, laid out on 360 × 640 points, always on the dark ground. Filled from top to bottom; its outer edge stays calm: apps
/// lay their own buttons over a story there.
struct RecapFinalePicture: View {
    let content: RecapShare.Content

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(title).font(.recap(25)).tracking(-0.6).lineLimit(1).minimumScaleFactor(0.6).padding(.bottom, 3)
            switch content.picture {
            case .persona: persona
            case .top: ForEach(Array(content.rows.enumerated()), id: \.offset) { i, row in top(row, first: i == 0, height: content.rows.count > 4 ? (i == 0 ? 106 : 88) : (i == 0 ? 140 : 110)) }
            case .summary: if content.rows.isEmpty { year } else { card(14) { RecapFinaleBoard(content: content) } }
            }
            Spacer(minLength: 0)
            HStack {
                Text([content.firstName, content.schoolYear].filter { !$0.isEmpty }.joined(separator: ", ")).font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(RecapLook.soft).lineLimit(1).minimumScaleFactor(0.5)
                Spacer()
                Text("Firka").font(.recap(17))
            }
        }
        .padding(.horizontal, 24).padding(.top, 36).padding(.bottom, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .foregroundStyle(RecapLook.fg)
        .background { RecapGround() }
        .environment(\.colorScheme, .dark)
        .environment(\.dynamicTypeSize, .large)
    }

    private var title: String {
        switch content.picture {
        case .persona: "Ilyen diák voltam"
        case .top: "A legjobb tárgyaim"
        case .summary: "Ez volt a tanévem"
        }
    }

    private func card(_ padding: CGFloat = 16, @ViewBuilder _ inside: () -> some View) -> some View {
        inside().padding(padding).frame(maxWidth: .infinity, alignment: .leading).modifier(RecapCardGround())
    }

    private var face: some View {
        ViewThatFits(in: .vertical) {
            ForEach([100, 84, 64], id: \.self) { RecapFinaleFace(emoji: content.emoji ?? "", name: content.persona ?? "", text: content.personaText, size: $0) }
        }
            .padding(16).frame(maxWidth: .infinity, maxHeight: .infinity).modifier(RecapCardGround())
    }

    @ViewBuilder private var persona: some View {
        face
        if !content.facts.isEmpty { card { figures } }
        if let best = content.best {
            card(14) {
                HStack(spacing: 12) {
                    Text(content.bestEmoji ?? "").font(.system(size: 36))
                    VStack(alignment: .leading, spacing: 1) {
                        Text("A legjobb tárgyam").font(.system(size: 14, weight: .medium)).foregroundStyle(RecapLook.soft)
                        Text(best).font(.recap(19)).tracking(-0.4).lineLimit(2).minimumScaleFactor(0.6).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }

    private var figures: some View {
        HStack(alignment: .top, spacing: 10) {
            ForEach(content.facts, id: \.label) { f in
                VStack(alignment: .leading, spacing: 1) {
                    Text("\(Int(f.value))").font(.recap(31)).tracking(-1.2).lineLimit(1).minimumScaleFactor(0.5)
                    Text(f.label).font(.system(size: 13, weight: .medium)).foregroundStyle(RecapLook.soft).lineLimit(2).minimumScaleFactor(0.8).fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    /// A subject, its average drawn from 1 to 5. The height is given: squeezed, the names would shrink until nobody can read them.
    private func top(_ row: RecapShare.Content.Row, first: Bool, height: CGFloat) -> some View {
        let grade = row.value.map { Rounding().grade($0) } ?? 5
        return VStack(alignment: .leading, spacing: first ? 11 : 8) {
            HStack(spacing: 12) {
                Text(row.emoji).font(.system(size: first ? 46 : 27))
                VStack(alignment: .leading, spacing: 1) {
                    Text(row.subject).font(first ? .recap(20) : .system(size: 17, weight: .semibold)).lineLimit(first ? 3 : 2).minimumScaleFactor(first ? 0.55 : 0.7).fixedSize(horizontal: false, vertical: true)
                    if let note = row.note { Text(note).font(.system(size: first ? 15 : 13, weight: .medium)).foregroundStyle(RecapLook.soft) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Text(row.shown).font(.recap(first ? 34 : 21)).tracking(-0.8).fixedSize()
            }
            GeometryReader { geo in
                Capsule().fill(RecapLook.rail)
                Capsule().fill(Color.grade(grade)).environment(\.colorScheme, .light).frame(width: geo.size.width * min(max(((row.value ?? 5) - 1) / 4, 0.03), 1))
            }
            .frame(height: first ? 10 : 6)
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .frame(maxWidth: .infinity).frame(height: height)
        .modifier(RecapCardGround())
    }

    /// Without the grades: the personality, the numbers, the fives in a row and the best day.
    @ViewBuilder private var year: some View {
        if content.week == nil { face } else {
            card(14) {
                HStack(spacing: 14) {
                    Text(content.emoji ?? "").font(.system(size: 52))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(content.persona ?? "").font(.recap(21)).tracking(-0.5).lineLimit(2).minimumScaleFactor(0.6)
                        if let best = content.best {
                            Text("Legjobb tárgy: \(best)").font(.system(size: 14, weight: .medium)).foregroundStyle(RecapLook.soft).lineLimit(2).minimumScaleFactor(0.8)
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        if !content.facts.isEmpty { card { figures } }
        if content.streak > 0 {
            card {
                VStack(alignment: .leading, spacing: 10) {
                    Text("\(content.streak) ötös egymás után").font(.recap(17)).tracking(-0.4).lineLimit(1).minimumScaleFactor(0.6)
                    HStack(spacing: 4) { ForEach(0..<min(content.streak, 10), id: \.self) { _ in RecapGradeTile(grade: 5, size: 13).frame(width: 24, height: 28) } }
                }
            }
        }
        if let week = content.week {
            card {
                VStack(alignment: .leading, spacing: 8) {
                    Text("A \(week.day) volt az én napom").font(.recap(17)).tracking(-0.4).lineLimit(1).minimumScaleFactor(0.6)
                    Text("Ötöseim napok szerint").font(.system(size: 13, weight: .medium)).foregroundStyle(RecapLook.soft)
                    RecapColumns(columns: RecapRhythmPage.columns(week.fives, best: week.best), on: true).frame(minHeight: 90, maxHeight: .infinity)
                }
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
                    Text(content.persona ?? "").recapFont(tight || small || typeSize.isAccessibilitySize ? 18 : 23).tracking(-0.5).lineLimit(typeSize.isAccessibilitySize ? nil : 2).minimumScaleFactor(0.5)
                        .fixedSize(horizontal: false, vertical: typeSize > .large)
                    if let best = content.best {
                        Text("Legjobb tárgy: \(best)").font(.system(tight ? .caption : .subheadline, weight: .medium)).foregroundStyle(RecapLook.soft).lineLimit(typeSize > .large ? nil : 2).minimumScaleFactor(0.7)
                            .fixedSize(horizontal: false, vertical: typeSize > .large)
                    }
                }
            }
            if !content.counts.isEmpty, !small { RecapFinaleCounts(counts: content.counts) }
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
            Text(f.decimals == 2 ? f.value.hu2 : "\(Int(f.value))").recapFont(small ? 19 : self.small ? 25 : 34).tracking(small ? -0.6 : -1.4).lineLimit(1).minimumScaleFactor(0.5)
            Text(f.label).font(.system(small ? .caption2 : .subheadline, weight: .medium)).foregroundStyle(RecapLook.soft).lineLimit(small ? 2 : nil).minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// How many there were of each grade.
private struct RecapFinaleCounts: View {
    let counts: [Int]

    var body: some View {
        HStack(spacing: 6) {
            ForEach(Array(counts.enumerated().reversed()), id: \.offset) { i, n in
                HStack(spacing: 5) {
                    RecapGradeTile(grade: i + 1, size: 12).frame(width: 21, height: 23)
                    Text("\(n)").font(.system(size: 15, weight: .bold)).lineLimit(1).minimumScaleFactor(0.6)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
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
                                RecapPill(text: rows[i].shown, grade: rows[i].level, size: columns == 2 ? 10 : 13).frame(maxWidth: columns == 1 ? 150 : rows[i].level == nil ? 62 : 22, alignment: .trailing)
                                    .fixedSize(horizontal: columns == 1, vertical: false)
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
    var size: CGFloat = 84
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(spacing: small ? 9 : 14) {
            Text(emoji).font(.system(size: size)).lineLimit(1)
            Text(name).font(.recap(small ? 28 : 33)).tracking(-0.8).minimumScaleFactor(0.5).lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                .fixedSize(horizontal: false, vertical: true)
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)  // "Témazáró-terminátor" would break inside its words
            if let text { Text(text).font(.system(.body, weight: .medium)).foregroundStyle(RecapLook.soft).fixedSize(horizontal: false, vertical: true) }
        }
        .multilineTextAlignment(.center)
    }
}
