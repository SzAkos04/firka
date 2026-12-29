import SwiftUI

/// A lesson in the upright week's narrow column: its short subject, its room and its test mark. The pages, the grid and
/// the block around it are the sideways week's (`WeekLandscape`).
struct UprightLabel: View {
    let lesson: Lesson
    let room: String?
    let test: Bool
    let look: BlockLook
    let width: CGFloat
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            let shown = width < 100 ? lesson.shortTitle : lesson.title  // an open iPhone Duo's days have the room
            // a word gets smaller, down to what can be read, before it is broken up
            let font = { (size: CGFloat) in BlockName.font(size, theme, type) }
            let whole = shown.wholeSize([12, 11, 10, 9, 8], across: width - 1 - (room == nil && lesson.substitute != nil ? 18 : 0), font)
            let title = Text(shown), short = shown.count < 8  // on one line at any size: "Magyar", "Fizika"
            (room == nil ? title.substituted(lesson) : title)
                .marked(look.marked).font(Font(font(whole ?? (short ? 8 : 12)))).lineLimit(short ? 1 : 2).minimumScaleFactor(short ? 0.5 : 0.7)
            if let room {
                Group {
                    if room.count < 5, lesson.substitute != nil {
                        // a number beside the substitute's sign, smaller if need be; else the sign under it: the time now has a colour of its own
                        ViewThatFits(in: .horizontal) {
                            ForEach([11, 9.5, 8], id: \.self) { size in
                                Text(room).substituted(lesson).font(.system(size: ThemeStyle.scaled(size, .caption2, type), weight: .medium)).lineLimit(1).fixedSize()
                            }
                            VStack(alignment: .leading, spacing: 0) { Text(room).lineLimit(1); Image(systemName: "person.2.fill") }
                        }
                    } else {
                        Text(room).substituted(lesson).lineLimit(2)
                    }
                }
                .font(.caption2.weight(.medium)).foregroundStyle(look.second)
            }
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
