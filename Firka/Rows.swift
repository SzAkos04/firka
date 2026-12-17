import SwiftUI

// MARK: - Rows used on several screens

struct LessonRow: View {
    let lesson: Lesson
    var active = false
    /// The test announced for it, shown as a line of its own.
    var test: AnnouncedTest?
    /// Home: the lesson is over, so is its test; no mark for it.
    var testOver = false

    var body: some View {
        // Személyre szabás can leave out the teacher and the room; a substitute is always named
        let p = Personalization.shared
        let teacher: String? = lesson.substitute ?? (p.showTeacher ? lesson.teacher : nil)
        let room: String? = p.showRoom ? lesson.room : nil
        let details: String = [lesson.status, teacher?.renamedTeacher, room].compactMap { $0 }.joined(separator: " · ")
        let titleColor: Color = lesson.cancelled ? .cancelled : lesson.substitute != nil ? .substituted : .primary
        let numberBackground: Color = (active ? Color.accent : Color.secondary).opacity(0.18)
        // a test is linked but not loaded (and not over): a mark of its own
        let bareTestMark: Bool = test == nil && lesson.testID != nil && !testOver
        // subject, state, time, room, then the test shown in the row; the icons as their own words
        let spokenLabel: String = [lesson.spoken, test?.line].compactMap { $0 }.joined(separator: ", ")
        let spokenValue: String = [bareTestMark ? "számonkérés" : nil, lesson.homeworkID != nil ? "házi feladat" : nil]
            .compactMap { $0 }.joined(separator: ", ")
        HStack(spacing: 12) {
            Group {
                // a university class has no lesson number: an icon instead of an empty circle
                if let n = lesson.number { Text("\(n)") } else { Image(systemName: "book.closed").font(.caption) }
            }
                .font(.headline.monospacedDigit())
                .frame(width: 28, height: 28)
                .background(numberBackground, in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(lesson.title)
                    .font(.body.weight(active ? .bold : .regular))
                    .strikethrough(lesson.cancelled)
                    .foregroundStyle(titleColor)
                Text(details).font(.caption).foregroundStyle(.secondary)
                if let t = test {
                    // an inline image, not a Label: in a List row a Label's icon moves the row's separator
                    Text("\(Image(systemName: "exclamationmark.bubble.fill")) \(t.line)")
                        .font(.caption.weight(.semibold)).foregroundStyle(Color.unjustified)  // the red that passes contrast
                }
            }
            Spacer()
            if bareTestMark { Image(systemName: "exclamationmark.bubble.fill").foregroundStyle(.red) }
            if lesson.homeworkID != nil { Image(systemName: "house.fill").foregroundStyle(.blue) }
            VStack(alignment: .trailing) {
                Text(lesson.start.time)
                Text(lesson.end.time).foregroundStyle(.secondary)
            }
            .font(.caption.monospacedDigit())
        }
        .densityRow()
        .accessibilityElement(children: .combine)
        .accessibilityLabel(spokenLabel)
        .accessibilityValue(spokenValue)
    }
}

struct GradeRow: View {
    let grade: Grade

    var body: some View {
        HStack(spacing: 12) {
            GradeBadge(text: grade.display, grade: grade.level)
            VStack(alignment: .leading, spacing: 2) {
                Text(grade.subject.name).font(.body)
                // text grades ("Nem írt" etc.) only have a short "-" badge, so spell them out here
                Text([grade.level == nil ? grade.text : nil, grade.topic ?? grade.mode ?? grade.kindText]
                        .compactMap { $0 }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(grade.date.hu("MMMd"))
                if let w = grade.weight, w != 100 { Text("\(w)%") }
                if !grade.isMidYear { Text(grade.kindText ?? "") }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .densityRow()
    }
}

struct TestRow: View {
    let test: AnnouncedTest

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(test.subject.name)
                Text([test.mode, test.topic].compactMap { $0 }.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Text(test.date.hu("MMMd EEE")).font(.caption)
        }
        .densityRow()
    }
}

struct HomeworkRow: View {
    let hw: Homework

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(hw.subject.name)
                Text((hw.html ?? "").strippingTags).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer()
            if hw.done == true {
                Label("Megoldva", systemImage: "checkmark.circle.fill").font(.caption).foregroundStyle(.secondary)
            } else {
                Text("Határidő: \(hw.due.hu("MMMd"))").font(.caption)
            }
        }
        .densityRow()
    }
}

/// A list row with the chosen density's spacing (Személyre szabás): never a fixed height, and compact gives way at
/// accessibility text sizes.
private struct DensityRow: ViewModifier {
    @Environment(\.dynamicTypeSize) private var size

    func body(content: Content) -> some View {
        content.padding(.vertical, Personalization.shared.density.rowPadding(accessibilitySize: size.isAccessibilitySize))
    }
}

extension View {
    func densityRow() -> some View { modifier(DensityRow()) }
}

extension AnnouncedTest {
    /// Its kind and topic for a lesson's row ("Írásbeli témazáró · Az Árpád-kor").
    var line: String {
        let text = [mode, topic].compactMap { $0 }.joined(separator: " · ")
        return text.isEmpty ? "Számonkérés" : text
    }
}
