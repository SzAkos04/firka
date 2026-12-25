import SwiftUI

/// A lesson in the upright week's narrow column: its short subject, its room and its test mark. The pages, the grid and
/// the block around it are the sideways week's (`WeekLandscape`).
struct UprightLabel: View {
    let lesson: Lesson
    let room: String?
    let test: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // the user's own name for it as it is
            let name = (lesson.subject?.raw ?? lesson.name ?? "Óra").capitalizedFirst
            Text(lesson.title == name ? DayGrid.shortSubject(name) : lesson.title)
                .font(.caption.weight(.semibold)).lineLimit(2)
            if let room { Text(room).font(.caption2).foregroundStyle(lesson.cancelled ? .primary : .secondary).lineLimit(2) }
            if test { Image(systemName: "exclamationmark.bubble.fill").font(.caption2).foregroundStyle(Color.unjustified) }
        }
        .minimumScaleFactor(0.7)
    }
}
