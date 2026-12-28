import SwiftUI

/// A lesson in the upright week's narrow column: its short subject, its room and its test mark. The pages, the grid and
/// the block around it are the sideways week's (`WeekLandscape`).
struct UprightLabel: View {
    let lesson: Lesson
    let room: String?
    let test: Bool
    let look: BlockLook
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            let shown = lesson.shortTitle
            let title = Text(shown)
            let short = shown.count < 8 && type <= .xLarge  // it gets smaller, not broken up; a large one would be cut
            (room == nil ? title.substituted(lesson) : title)
                .marked(look.marked).blockName().lineLimit(short ? 1 : 2).minimumScaleFactor(short ? 0.6 : 0.7)
            if let room { Text(room).substituted(lesson).font(.caption2.weight(.medium)).foregroundStyle(look.second).lineLimit(2) }
            if test { Image(systemName: "exclamationmark.bubble.fill").font(.caption2).foregroundStyle(Color.unjustified) }
        }
        .minimumScaleFactor(0.7)
    }
}

extension Lesson {
    /// Its subject's everyday short name, for a narrow column; the user's own name for it as it is.
    var shortTitle: String {
        let name = (subject?.raw ?? name ?? "Óra").capitalizedFirst
        return title == name ? DayGrid.shortSubject(name) : title
    }
}
