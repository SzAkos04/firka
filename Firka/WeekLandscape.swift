import SwiftUI

/// Órarend turned sideways: the shown day's week on one time axis (a working Saturday too), the time now, and a tap
/// on a lesson (or on lessons sharing its time) for their exact times and rooms. A long day scrolls, opening at now.
/// The weeks are pages side by side: a swipe drags the next one in, as a page turns.
/// The upright whole week is the same pages (`upright`).
struct WeekLandscape<Empty: View>: View {
    let week: Date
    let today: Date
    /// A week's days: Mon–Fri, plus a weekend day with lessons.
    let days: (Date) -> [Date]
    /// A weekend day with real lessons: its header says "munkanap".
    let workingWeekend: (Date) -> Bool
    /// A week's lessons at hand, without events and hidden ones.
    let lessons: (Date) -> [Lesson]
    let title: String
    /// "Ma" has nothing to do.
    let atToday: Bool
    /// The week "Ma" leads to (on a free weekend, the coming one).
    let todayWeek: Date
    let move: (Int) -> Void
    let open: (Lesson) -> Void
    /// What a week still loading is drawn as (`Skeleton`); empty for any other.
    var skeleton: (Date) -> [Lesson] = { _ in [] }
    /// The shown week is the cache's, its download failed: the retry; nil when it's current.
    var stale: (() -> Void)?
    /// What the school's calendar says of a day, shown in its column when it has no lessons.
    var reasons: (Date) -> [SchoolBreak.Reason] = { _ in [] }
    /// Upright: a week's lessons with a test, to mark them; nil sideways. Then a block says its short subject and room
    /// however narrow, a lesson alone at its time opens at a tap, and "Ma" is the toolbar's.
    var upright: ((Date) -> Set<Lesson.Occurrence>)?
    /// How far left of the middle its title stands (`TimetableView`): off an open iPhone Duo's fold.
    var aside: CGFloat = 0
    /// A week without lessons (a break, or one that didn't load).
    @ViewBuilder let empty: (Date) -> Empty
    @State private var position = ScrollPosition(idType: Date.self)
    /// A swipe or a turn is under way: only its rest picks the week, not the layout settling (it rests at the first page).
    @State private var turning = false
    @State private var insets = EdgeInsets()
    /// Where the pages are centred (`TimetableNav.weekPages`): the week it opened on, moved only when the shown week
    /// reaches an edge or comes from far away, so the pages don't shift under the finger on every turn.
    @State private var anchor: Date?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.theme) private var theme
    /// Where the arrows are taking it: a second tap before the slide ends goes a week further, not the same week again.
    @State private var pending: Date?

    /// Sideways the last day keeps clear of the screen's edge also where nothing is at that side (iPhone Duo).
    private var sides: EdgeInsets { EdgeInsets(top: 0, leading: insets.leading, bottom: 0, trailing: upright == nil ? max(insets.trailing, 8) : insets.trailing) }

    private var weeks: [Date] { TimetableNav.weekPages(anchor: anchor ?? week, today: today) }

    var body: some View {
        let weeks = weeks
        VStack(spacing: 0) {
            VStack(spacing: 0) {
                header
                if let stale {
                    HStack(spacing: 8) {
                        Label(ListState.staleNote(failed: true, isEmpty: false)!, systemImage: "exclamationmark.triangle")
                            .font(.footnote).foregroundStyle(Color.pending).lineLimit(2)
                            .accessibilityIdentifier("landscapeStale")
                        Button("Újrapróbálás", action: stale).font(.footnote).buttonStyle(.borderless).accentAction()
                    }
                    .padding(.horizontal).padding(.bottom, 2)
                }
            }
            ScrollView(.horizontal) {
                LazyHStack(spacing: 0) {
                    ForEach(weeks, id: \.self) { w in
                        // a size of its own, the week drawn in it: to open on the shown week iOS measures every page before it,
                        // and with their lessons that took over a second, while the phone was already turned
                        Color.clear.containerRelativeFrame(.horizontal).overlay {
                            WeekPage(days: days(w), lessons: lessons(w), skeleton: skeleton(w), today: today, working: Set(days(w).filter(workingWeekend)), tests: upright?(w), insets: sides, reasons: reasons, open: open) { empty(w) }
                                .padding(.leading, sides.leading).padding(.trailing, sides.trailing)
                        }
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.paging)
            .scrollPosition($position)
            // from its first frame on: else the first of all the pages flashes before the shown week
            .defaultScrollAnchor(UnitPoint(x: Double(weeks.firstIndex(of: week) ?? 0) / Double(max(weeks.count - 1, 1)), y: 0), for: .initialOffset)
            .scrollIndicators(.hidden)
            // the page has come to rest (a swipe, an arrow, "Ma"): that week is the shown one; changing it mid-slide stops the slide
            .onScrollPhaseChange { _, phase, context in
                if phase == .interacting { turning = true }
                let g = context.geometry
                guard phase == .idle, turning, g.containerSize.width > 0 else { return }
                turning = false
                pending = nil
                let i = Int((g.contentOffset.x / g.containerSize.width).rounded())
                let weeks = weeks
                guard weeks.indices.contains(i), weeks[i] != week else { return }
                go(to: weeks[i])
            }
            // a turn of the phone changes the page width: keep the shown week in place, not the old offset
            .onGeometryChange(for: CGFloat.self, of: \.size.width) { _ in Task { position.scrollTo(id: week) } }  // once the pages have the new width
            .accessibilityIdentifier("weekPages")
            // edge to edge, so a page is as wide as a paging step; each page keeps clear of the notch itself
            .ignoresSafeArea(.container, edges: .horizontal)
            .modifier(BarCover())
        }
        .onGeometryChange(for: EdgeInsets.self, of: \.safeAreaInsets) { insets = $0 }
        .themedGround()
        .toolbar {
            // upright; sideways the bar is hidden, and it is in the header
            if upright != nil { ToolbarItem(placement: .topBarTrailing) { Button("Ma") { turn(to: todayWeek) }.disabled(atToday) } }
        }
        .onAppear { anchor = week }
        .onChange(of: week) {
            // shown from elsewhere (upright, a notification), or at an edge: re-centred, then put in place at once
            anchor = TimetableNav.anchor(week: week, anchor: anchor ?? week, today: today)
            position.scrollTo(id: week)
        }
    }

    private func go(to w: Date) { move(Calendar.hu.dateComponents([.weekOfYear], from: week, to: w).weekOfYear ?? 0) }

    /// The arrows and "Ma" slide the page in, as a swipe does; with Reduce Motion it is there at once.
    private func turn(to w: Date) {
        guard weeks.contains(w) else { return }  // ponytail: more than a year of quick taps ahead of the slide
        if reduceMotion { return go(to: w) }
        turning = true
        pending = w
        withAnimation { position.scrollTo(id: w) }
    }

    private var header: some View {
        HStack(spacing: 4) {
            Spacer()
            WeekArrow(forward: false) { turn(to: (pending ?? week).adding(days: -7)) }
            Text(title).themeFont(theme.style.week.size, theme.style.week.weight, as: .headline).lineLimit(1).minimumScaleFactor(0.6).accessibilityIdentifier("weekTitle")
            WeekArrow(forward: true) { turn(to: (pending ?? week).adding(days: 7)) }
            Spacer()
        }
        .padding(.trailing, 2 * aside)
        .font(.title3.weight(.semibold))
        .overlay(alignment: .trailing) {
            // the upright toolbar's "Ma" (the bar is hidden sideways)
            if upright == nil { Button { turn(to: todayWeek) } label: {
                let label = Text("Ma").foregroundStyle(atToday ? Color.secondary : .primary).lineLimit(1)
                    .padding(.horizontal, 14).frame(minWidth: 56, minHeight: 44)  // grows with large text, never clips
                if #available(iOS 26, *) { label.glassEffect(.regular.interactive(), in: .capsule) } else { label }
            }
            .buttonStyle(.plain)
            .disabled(atToday)
            .accessibilityIdentifier("weekToday") }
        }
        .padding(.horizontal)
        .padding(.top, 4)
    }
}

/// One week's page: its days over the lessons on a time axis.
private struct WeekPage<Empty: View>: View {
    let days: [Date]
    let lessons: [Lesson]
    let skeleton: [Lesson]
    let today: Date
    /// Its weekend days with real lessons, which say "munkanap".
    let working: Set<Date>
    /// Upright only: the lessons with a test.
    let tests: Set<Lesson.Occurrence>?
    /// The room it leaves at its sides; the ground behind its days fills it.
    let insets: EdgeInsets
    let reasons: (Date) -> [SchoolBreak.Reason]
    let open: (Lesson) -> Void
    @ViewBuilder let empty: Empty
    @Environment(\.theme) private var theme
    @ScaledMetric(relativeTo: .caption2) private var gutter = 42.0  // the time-now chip fits: a page clips
    @ScaledMetric(relativeTo: .caption) private var least = DayGrid.leastPerHour

    var body: some View {
        VStack(spacing: 0) {
            dayHeaders
            ZStack {
                if !lessons.isEmpty { GeometryReader { geo in grid(lessons, size: geo.size) } }
                else if !skeleton.isEmpty { GeometryReader { geo in grid(skeleton, size: geo.size, known: false) }.skeleton() }
                else { empty.frame(maxHeight: .infinity) }
            }
            .animation(.easeOut(duration: 0.2), value: lessons.isEmpty)  // the lessons fade in over their shapes
        }
    }

    private var dayHeaders: some View {
        HStack(spacing: 0) {
            ForEach(days, id: \.self) { d in  // labels, not buttons: a lesson is what to tap here
                Group {
                    if tests != nil {
                        // the week strip's days, today as the picked one; Kockás füzet's circle is for a day picked by hand
                        DaySlot(content: DayContent(letter: d.dayLetter, number: d.hu("d"), name: d.hu("EEEE").capitalizedFirst,
                                                    selected: d == today && theme != .kockas, today: d == today, hasTest: false))
                    } else {
                        WeekDayLine(day: d, today: d == today, working: working.contains(d))
                    }
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(d.hu("MMMMd EEEE"))\(d == today ? ", ma" : "")")
                .accessibilityIdentifier("weekDay")
            }
        }
        .padding(.leading, gutter)
        .padding(.bottom, 2)
    }

    /// `known`: false for the shapes of a week still loading, which nothing is on or over in.
    private func grid(_ lessons: [Lesson], size: CGSize, known: Bool = true) -> some View {
        let byDay = Dictionary(grouping: lessons) { $0.start.startOfDay }
        let span = DayGrid.layout(lessons).span
        let perHour = DayGrid.perHour(height: size.height - 18, span: span, least: least)
        let y = { (m: Int) in DayGrid.offset(m, top: span.lowerBound, perHour: perHour) }
        let column = (size.width - gutter) / CGFloat(max(days.count, 1))
        let x = { (d: Date) in gutter + column * CGFloat(days.firstIndex(of: d) ?? 0) }
        // a day longer than the screen opens at the time now (this week) instead of 8:00, unless that is in sight from there
        let opening = DayGrid.minute(TimetableNav.entryClock(now: Date()))
        let start = known && perHour <= least && days.contains(today) && span.contains(opening) && y(opening) > size.height / 2
            ? Double(opening - span.lowerBound) / Double(span.upperBound - span.lowerBound) : 0
        let look = theme.week
        return ScrollView(.vertical) {
            TimelineView(.everyMinute) { ctx in
                let clock = TimetableNav.entryClock(now: ctx.date), now = DayGrid.minute(clock)
                let nowShown = known && days.contains(today) && span.contains(now) && !lessons.isEmpty
                ZStack(alignment: .topLeading) {
                    if let tint = look.today, days.contains(today) {
                        RoundedRectangle(cornerRadius: 14).fill(tint).frame(width: column, height: y(span.upperBound) + 4).offset(x: x(today), y: -2)
                    }
                    if look.ruler { ruler(span, y: y, now: known && days.contains(today) ? now : nil) }
                    ForEach(Array(stride(from: span.lowerBound, through: span.upperBound, by: 60)), id: \.self) { m in
                        Rectangle().fill(look.line).frame(width: size.width - gutter, height: 0.5).offset(x: gutter, y: y(m))
                        if !nowShown || abs(y(m) - y(now)) > 14 {
                            Text("\(m / 60)").themeFont(12.5, look.hour, as: .caption2).monospacedDigit().foregroundStyle(.second)
                                .padding(.horizontal, 2).background(theme.style.noteGround ?? .clear, in: RoundedRectangle(cornerRadius: 3))  // over the paper's lines
                                .fixedSize().frame(width: gutter - (look.ruler ? 20 : 8), height: 0, alignment: .trailing).offset(y: y(m))
                        }
                    }
                    if nowShown {  // under the lessons: it never crosses their text
                        Rectangle().fill(Color.primary.opacity(0.25)).frame(width: size.width - gutter, height: 1).offset(x: gutter, y: y(now))
                        Rectangle().fill(look.now).frame(width: column, height: 3).offset(x: x(today), y: y(now) - 1)
                    }
                    ForEach(days, id: \.self) { d in
                        if known, byDay[d] == nil, case let why = reasons(d), !why.isEmpty {
                            WeekDayOff(day: d, reasons: why, width: column - 7, height: y(span.upperBound) - 2).offset(x: x(d) + 2, y: 1)
                        }
                        let layout = DayGrid.layout(byDay[d] ?? [])
                        ForEach(layout.blocks, id: \.lesson.id) { b in
                            let lane = (column - 4) / CGFloat(b.lanes)
                            WeekBlock(block: b, group: layout.group(of: b.lesson.id), over: known && (d < today || d == today && now >= b.to),
                                      elapsed: (known && d == today ? b.elapsed(at: now) : nil).map { y(b.from + $0) - y(b.from) },
                                      test: tests.map { $0.contains(b.lesson.occurrence) }, open: open)
                                .frame(width: lane - 3, height: max(y(b.to) - y(b.from) - 2, 1))
                                .offset(x: x(d) + 2 + lane * CGFloat(b.lane), y: y(b.from) + 1)
                        }
                    }
                    if nowShown {
                        // sized by its text (large text too), centred on the line by a zero-height frame
                        Text(clock.time).font(.caption2.weight(.bold).monospacedDigit()).foregroundStyle(look.onChip)
                            .fixedSize().padding(.horizontal, 4).padding(.vertical, 2)
                            .background { if theme == .kockas { Pen.Mark().fill(look.chip) } else { Capsule().fill(look.chip) } }
                            .frame(width: gutter, height: 0, alignment: .trailing).offset(y: y(now))
                            .accessibilityHidden(true)
                    }
                }
                .frame(width: size.width, height: y(span.upperBound) + 8, alignment: .topLeading)
                .padding(.top, 10)  // the first hour whole
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .defaultScrollAnchor(UnitPoint(x: 0, y: start))
        .accessibilityIdentifier("weekGrid")
    }

    /// Negyvenöt's ruler beside the hours, as beside a day's lessons.
    private func ruler(_ span: ClosedRange<Int>, y: @escaping (Int) -> Double, now: Int?) -> some View {
        Canvas { ctx, size in
            for m in stride(from: span.lowerBound, through: span.upperBound, by: 5) {
                let long: CGFloat = m % 60 == 0 ? 14 : m % 30 == 0 ? 9 : 5
                var p = Path()
                p.move(to: CGPoint(x: size.width - long, y: y(m) + 2)); p.addLine(to: CGPoint(x: size.width - 1, y: y(m) + 2))
                ctx.stroke(p, with: .color(now.map { m < $0 } == true ? Negyvenot.passed : .primary), style: StrokeStyle(lineWidth: 2, lineCap: .round))
            }
        }
        .frame(width: 16, height: y(span.upperBound) + 4).offset(x: gutter - 19, y: -2)
        .accessibilityHidden(true)
    }
}

/// A day without lessons: why, by the name and the sign its card has in the day list, in the middle of its empty column.
struct WeekDayOff: View {
    let day: Date
    let reasons: [SchoolBreak.Reason]
    let width: CGFloat, height: CGFloat
    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var type

    nonisolated static let sizes: [CGFloat] = [12, 11, 10, 9, 8, 7, 6]
    /// From the column's middle to that of its part in sight: a long day opens at the time now, and scrolls.
    nonisolated static func shift(seen: ClosedRange<CGFloat>, column: CGFloat) -> CGFloat {
        let top = max(0, seen.lowerBound), end = min(column, seen.upperBound)
        return end > top ? (top + end - column) / 2 : 0
    }

    var body: some View {
        VStack(spacing: 14) {
            ForEach(reasons.indices, id: \.self) { i in
                let title = reasons[i].title, font = { (size: CGFloat) in BlockName.font(size, theme, type) }
                VStack(spacing: 5) {
                    Image(systemName: reasons[i].symbol).font(.title3).foregroundStyle(.purple)
                    // a long word gets smaller, never broken up
                    Text(title).font(Font(font(title.wholeSize(Self.sizes, across: width - 3, font) ?? 6))).foregroundStyle(.second)
                        .multilineTextAlignment(.center).lineLimit(title.split(separator: " ").count).minimumScaleFactor(0.6)
                }
            }
        }
        .frame(width: width, height: height)
        .visualEffect { [height] name, at in
            let seen = at.bounds(of: .scrollView(axis: .vertical)).map { $0.minY...$0.maxY } ?? 0...height
            return name.offset(y: Self.shift(seen: seen, column: height))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(day.hu("EEEE")): \(reasons.map(\.title).joined(separator: ", "))")
        .accessibilityIdentifier("weekDayOff")
    }
}

/// A block's ground, or a part of it from its top (nil: all of its width or height), within its round corners. Drawn in that
/// shape, not cut out by a mask: that had every lesson drawn apart on every frame, and the week's fade stuttered.
struct BlockPart: Shape {
    let radius: CGFloat
    var left: CGFloat = 0
    var width: CGFloat?, height: CGFloat?

    func path(in r: CGRect) -> Path {
        let whole = RoundedRectangle(cornerRadius: radius, style: .continuous).path(in: r)
        if width == nil, height == nil { return whole }
        return whole.intersection(Path(CGRect(x: r.minX + left, y: r.minY, width: width ?? r.width - left, height: height ?? r.height)))
    }
}

/// A lesson in the week: subject and room. A tap lists it with the lessons sharing its time, with exact times.
private struct WeekBlock: View {
    let block: DayGrid.Block
    let group: [DayGrid.Block]
    /// It has ended.
    let over: Bool
    /// How far the lesson on now has got, in points.
    let elapsed: Double?
    /// Upright: whether it has a test; nil sideways.
    let test: Bool?
    let open: (Lesson) -> Void
    @State private var showing = false
    @Environment(\.theme) private var theme

    var body: some View {
        let l = block.lesson
        let room = l.room?.knownRoom
        let look = theme.block(l.cancelled ? .cancelled : elapsed != nil ? .now : l.substitute != nil ? .substituted : over ? .over : .ahead, over: over)
        let edge: CGFloat = look.edge == nil ? 0 : 3
        Button { if test != nil && group.count == 1 { open(l) } else { showing = true } } label: {
            GeometryReader { geo in
                let narrow = geo.size.width < 60, short = geo.size.height < 30
                let name = geo.size.width < 100 ? l.shortTitle : l.title  // a small phone's six days, lessons side by side
                VStack(alignment: .leading, spacing: 0) {
                    if let test {
                        UprightLabel(lesson: l, room: room, test: test, look: look, width: geo.size.width - 9 - edge)
                    } else if short {
                        // the subject's short name where the whole one would be cut
                        let line = { (name: String) in
                            (Text(name).substituted(l) + Text(narrow ? "" : room.map { " · \($0)" } ?? "").foregroundStyle(look.second)).blockName().lineLimit(1)
                        }
                        ViewThatFits(in: .horizontal) { line(name); line(l.shortTitle) }
                    } else {
                        BlockLines(name: name, short: l.shortTitle) { name, limit in
                            VStack(alignment: .leading, spacing: 0) {
                                // the sign at the room, or here when that isn't shown
                                (narrow || room == nil ? Text(name).substituted(l) : Text(name)).marked(look.marked).blockName().lineLimit(limit)
                                if !narrow, let room { Text(room).substituted(l).font(.caption2).foregroundStyle(look.second).lineLimit(1) }
                            }
                        }
                    }
                }
                .strikethrough(l.cancelled)
                .foregroundStyle(look.ink)
                .padding(.leading, 6 + edge).padding(.trailing, 3).padding(.top, short ? 1 : 4)
                .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
            }
            .clipped()  // a short lesson's text
            .background {  // over the hour lines and the time now
                let left: CGFloat = theme == .kockas ? 3 : 0
                BlockPart(radius: look.radius).fill(look.fill)
                if let color = look.edge { BlockPart(radius: look.radius, left: left, width: edge).fill(color) }
                if let elapsed, let color = look.passed { BlockPart(radius: look.radius, left: left, width: look.edge == nil ? nil : edge, height: elapsed).fill(color) }
            }
            .overlay { if let color = look.outline { Rectangle().strokeBorder(color, style: StrokeStyle(lineWidth: look.dashed ? 1.5 : 1, dash: look.dashed ? [4, 3] : [])) } }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(l.spoken)
        .accessibilityValue(l.spokenMarks(test: test ?? (l.testID != nil)))
        .accessibilityIdentifier("weekBlock")
        .popover(isPresented: $showing) {
            VStack(alignment: .leading, spacing: 0) {
                Text(l.start.hu("MMMMd EEEE")).font(.footnote).foregroundStyle(.second).padding(.horizontal).padding(.vertical, 8)
                ForEach(group, id: \.lesson.id) { b in
                    Divider()
                    Button { showing = false; open(b.lesson) } label: {
                        HStack(spacing: 12) {
                            Text(b.lesson.span).font(.subheadline.monospacedDigit())
                            VStack(alignment: .leading, spacing: 1) {
                                Text(b.lesson.title).font(.subheadline.weight(.semibold))
                                    .strikethrough(b.lesson.cancelled).foregroundStyle(b.lesson.cancelled ? Color.cancelled : .primary)
                                Text([b.lesson.status, b.lesson.room?.knownRoom].compactMap { $0 }.joined(separator: " · "))
                                    .font(.caption).foregroundStyle(.second)
                            }
                            Spacer(minLength: 8)
                            Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                        }
                        .padding(.horizontal).padding(.vertical, 9)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("weekPopoverRow")
                }
            }
            .padding(.bottom, 4)
            .frame(minWidth: 300)
            .presentationCompactAdaptation(.popover)
        }
    }
}

/// A taller block's subject and room: the subject's name, or its short one where the block hasn't the height.
struct BlockLines<Lines: View>: View {
    let name: String
    let short: String
    @ViewBuilder let lines: (_ name: String, _ limit: Int?) -> Lines

    var body: some View {
        // unlimited and at its own height, so a cut name doesn't pass as fitting
        ViewThatFits(in: .vertical) { lines(name, nil).fixedSize(horizontal: false, vertical: true); lines(short, 2) }
    }
}

struct BlockName: ViewModifier {
    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var type
    func body(content: Content) -> some View { content.font(theme.style.row == nil ? .caption.weight(.semibold) : Font(Self.font(12, theme, type))) }

    /// The rows' own typeface, where the theme has one.
    static func font(_ size: CGFloat, _ theme: AppTheme, _ type: DynamicTypeSize) -> UIFont {
        theme.style.row == nil ? .systemFont(ofSize: ThemeStyle.scaled(size, .caption1, type, limit: 4), weight: .semibold)
            : theme.style.face.ui(ThemeStyle.scaled(size, .caption1, type), .medium)
    }
}

extension View {
    /// A subject's name in the week.
    func blockName() -> some View { modifier(BlockName()) }
}

extension Text {
    /// Said by a sign too: on now, its colour is that of any other.
    func substituted(_ l: Lesson) -> Text { l.substitute == nil || l.cancelled ? self : Text("\(Image(systemName: "person.2.fill")) \(self)") }
    /// Under the marker, for what is on now in Kockás füzet.
    @MainActor @ViewBuilder func marked(_ on: Bool) -> some View { if on { marked(reach: 3) } else { self } }
}
