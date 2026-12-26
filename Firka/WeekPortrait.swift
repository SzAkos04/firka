import SwiftUI

/// A lesson in the upright week's narrow column: its short subject, its room and its test mark. The pages, the grid and
/// the block around it are the sideways week's (`WeekLandscape`).
struct UprightLabel: View {
    let lesson: Lesson
    let room: String?
    let test: Bool
    let look: BlockLook

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // the user's own name for it as it is
            let name = (lesson.subject?.raw ?? lesson.name ?? "Óra").capitalizedFirst
            let title = Text(lesson.title == name ? DayGrid.shortSubject(name) : lesson.title)
            (room == nil ? title.substituted(lesson) : title)
                .marked(look.marked).blockName().lineLimit(2)
            if let room { Text(room).substituted(lesson).font(.caption2.weight(.medium)).foregroundStyle(look.second).lineLimit(2) }
            if test { Image(systemName: "exclamationmark.bubble.fill").font(.caption2).foregroundStyle(Color.unjustified) }
        }
        .minimumScaleFactor(0.7)
    }
}
