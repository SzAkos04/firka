import SwiftUI

/// The day as a time grid (Órarend › Időrács): lessons at their real times, overlapping ones side by side, free time
/// marked. One List row, so the day's events, tests, hidden-lesson footer and empty states stay the list's own.
struct DayTimeline: View {
    /// The shown lessons (no events); hidden ones among them are drawn faded.
    let lessons: [Lesson]
    var hidden: [Lesson] = []
    var tests: [String: AnnouncedTest] = [:]
    /// Opens a lesson's details: buttons, since several NavigationLinks in one List row would all open at a tap.
    let open: (Lesson) -> Void
    @ScaledMetric(relativeTo: .body) private var perHour = 58.0
    @ScaledMetric(relativeTo: .caption2) private var gutter = 30.0

    var body: some View {
        let g = DayGrid.layout(lessons)
        let top = g.span.lowerBound, perHour = perHour, gutter = gutter
        let y = { (minute: Int) -> CGFloat in CGFloat(minute - top) / 60 * perHour }
        ZStack(alignment: .topLeading) {
            ForEach(Array(stride(from: g.span.lowerBound, through: g.span.upperBound, by: 60)), id: \.self) { m in
                HStack(spacing: 6) {
                    Text("\(m / 60)").font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                        .frame(width: gutter - 6, alignment: .trailing)
                    Rectangle().fill(Color(.separator)).frame(height: 0.5)
                }
                .frame(height: 1)
                .offset(y: y(m))
            }
            .accessibilityHidden(true)
            GeometryReader { geo in
                let width = geo.size.width - gutter
                ForEach(g.free, id: \.from) { f in
                    FreeTime(free: f)
                        .frame(width: width, height: y(f.to) - y(f.from))
                        .offset(x: gutter, y: y(f.from))
                        .accessibilitySortPriority(Self.order(f.from, lane: 0))
                }
                ForEach(g.blocks, id: \.lesson.id) { b in
                    let lane = width / CGFloat(b.lanes)
                    Button { open(b.lesson) } label: { LessonBlock(lesson: b.lesson, test: tests[b.lesson.id], long: b.to - b.from >= 60) }
                        .buttonStyle(.plain)  // each block its own button, not the whole row
                        .frame(width: lane - 3, height: max(y(b.to) - y(b.from) - 3, 1))
                        .opacity(hidden.contains(b.lesson) ? 0.45 : 1)
                        .hideLessonActions(b.lesson, swipe: false)
                        .offset(x: gutter + lane * CGFloat(b.lane), y: y(b.from) + 1.5)
                        .accessibilitySortPriority(Self.order(b.from, lane: b.lane))
                        .accessibilityIdentifier("timelineBlock")
                }
            }
            // now, on today's grid
            TimelineView(.everyMinute) { ctx in
                let now = DayGrid.minute(ctx.date)
                if lessons.first?.start.startOfDay == ctx.date.startOfDay, g.span.contains(now) {
                    HStack(spacing: 0) {
                        Circle().fill(.red).frame(width: 8, height: 8)
                        Rectangle().fill(.red).frame(height: 1.5)
                    }
                    .frame(height: 8)
                    .offset(x: gutter - 6, y: y(now) - 4)
                }
            }
            .accessibilityHidden(true)
        }
        .frame(height: y(g.span.upperBound) + 4, alignment: .topLeading)
        .accessibilityElement(children: .contain)
        .listRowInsets(EdgeInsets(top: 14, leading: 6, bottom: 10, trailing: 10))
    }

    /// A block's colour (its edge, and its background at `tintOpacity`) and its subject's: as the list row's.
    static func tint(_ l: Lesson) -> Color { l.cancelled ? .cancelled : l.substitute != nil ? .substituted : .accentColor }
    static let tintOpacity = 0.08
    /// Time and room: the system grey is too light on a tint.
    static let detailColour = Color(.label).opacity(0.72)
    static func titleColour(_ l: Lesson) -> Color { l.cancelled ? .cancelled : l.substitute != nil ? .substituted : .primary }
    /// The free-time pill's background.
    static let pillFill = Color(.tertiarySystemFill)

    /// VoiceOver reads by time (then left to right), not by where SwiftUI put the views.
    static func order(_ minute: Int, lane: Int) -> Double { -Double(minute * 100 + lane) }
}

private struct LessonBlock: View {
    let lesson: Lesson
    let test: AnnouncedTest?
    /// An hour or more: room for a second line of a long name.
    let long: Bool

    var body: some View {
        let colour = DayTimeline.tint(lesson)
        HStack(spacing: 0) {
            colour.frame(width: 3)
            VStack(alignment: .leading, spacing: 1) {
                // a short block has no room for the test's line: its icon goes before the title
                Text("\(test != nil && !long ? Text(Image(systemName: "exclamationmark.bubble.fill")).foregroundStyle(Color.unjustified) + Text(" ") : Text(""))\([lesson.number.map { "\($0)." }, lesson.title].compactMap { $0 }.joined(separator: " "))")
                    .font(.footnote.weight(.semibold)).lineLimit(long ? 2 : 1)
                    .strikethrough(lesson.cancelled)
                    .foregroundStyle(DayTimeline.titleColour(lesson))
                Text([lesson.status, "\(lesson.start.time)–\(lesson.end.time)", lesson.room].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption2).foregroundStyle(DayTimeline.detailColour).lineLimit(1)
                if let t = test, long {
                    Text("\(Image(systemName: "exclamationmark.bubble.fill")) \(t.line)").font(.caption2.weight(.semibold))
                        .foregroundStyle(Color.unjustified).lineLimit(1)
                }
            }
            .padding(.horizontal, 6).padding(.vertical, 3)
            .frame(maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .topLeading)  // the lesson's height, not the text's
        }
        .background(colour.opacity(DayTimeline.tintOpacity))
        .background(Color(.secondarySystemGroupedBackground))  // over the hour lines
        .clipShape(RoundedRectangle(cornerRadius: 7))
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([lesson.spoken, test?.line].compactMap { $0 }.joined(separator: ", "))
        .accessibilityValue([test == nil && lesson.testID != nil ? "számonkérés" : nil, lesson.homeworkID != nil ? "házi feladat" : nil]
            .compactMap { $0 }.joined(separator: ", "))
    }
}

/// A gap of half an hour or more: a small pill in its middle.
private struct FreeTime: View {
    let free: DayGrid.Free
    var body: some View {
        Text("Szabad · \(DayGrid.length(free.to - free.from))")
            .font(.caption2).foregroundStyle(DayTimeline.detailColour)
            .padding(.horizontal, 10).padding(.vertical, 3)
            .background(DayTimeline.pillFill, in: Capsule())
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Szabad idő, \(Self.time(free.from))–\(Self.time(free.to))")
    }
    static func time(_ m: Int) -> String { String(format: "%02d:%02d", m / 60, m % 60) }
}
