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
    /// The shown week is the cache's, its download failed: the retry; nil when it's current.
    var stale: (() -> Void)?
    /// Upright: a week's lessons with a test, to mark them; nil sideways. Then a block says its short subject and room
    /// however narrow, a lesson alone at its time opens at a tap, and "Ma" is the toolbar's.
    var upright: ((Date) -> Set<Lesson.Occurrence>)?
    /// A week without lessons (a break, one still loading, or one that didn't load).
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

    private var weeks: [Date] { TimetableNav.weekPages(anchor: anchor ?? week, today: today) }

    var body: some View {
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
            ScrollView(.horizontal) {
                LazyHStack(spacing: 0) {
                    ForEach(weeks, id: \.self) { w in
                        WeekPage(days: days(w), lessons: lessons(w), today: today, working: Set(days(w).filter(workingWeekend)), tests: upright?(w), open: open) { empty(w) }
                            .padding(.leading, insets.leading).padding(.trailing, insets.trailing)
                            .containerRelativeFrame(.horizontal)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.paging)
            .scrollPosition($position)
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
        }
        .onGeometryChange(for: EdgeInsets.self, of: \.safeAreaInsets) { insets = $0 }
        .background { GroundSlot().ignoresSafeArea() }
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
            Text(title).themeFont(18, .bold, as: .headline).lineLimit(1).accessibilityIdentifier("weekTitle")
            WeekArrow(forward: true) { turn(to: (pending ?? week).adding(days: 7)) }
            Spacer()
        }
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
    let today: Date
    /// Its weekend days with real lessons, which say "munkanap".
    let working: Set<Date>
    /// Upright only: the lessons with a test.
    let tests: Set<Lesson.Occurrence>?
    let open: (Lesson) -> Void
    @ViewBuilder let empty: Empty
    @ScaledMetric(relativeTo: .caption2) private var gutter = 42.0  // the time-now chip fits: a page clips
    @ScaledMetric(relativeTo: .caption) private var least = DayGrid.leastPerHour
    @ScaledMetric(relativeTo: .subheadline) private var dot = 28.0

    var body: some View {
        VStack(spacing: 0) {
            dayHeaders
            if lessons.isEmpty { empty.frame(maxHeight: .infinity) }
            else { GeometryReader { geo in grid(size: geo.size) } }
        }
    }

    private var dayHeaders: some View {
        HStack(spacing: 0) {
            ForEach(days, id: \.self) { d in  // labels, not buttons: a lesson is what to tap here
                let number = Text(d.hu("d"))
                    .font(.subheadline.weight(.semibold).monospacedDigit()).lineLimit(1).fixedSize()
                    .foregroundStyle(d == today ? Color(.systemBackground) : .primary)
                    .frame(minWidth: dot, minHeight: dot)  // grows with the digits: they stay inside today's circle
                    .background { if d == today { Circle().fill(Color.accent) } }
                let letter = Text(d.dayLetter).font(.caption).foregroundStyle(.second).lineLimit(1).fixedSize()
                let label = Text("munkanap").font(.caption2).foregroundStyle(.second).lineLimit(1).fixedSize()
                // large text in a narrow column: the letter, then "munkanap" give way; the date always shows
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 5) { letter; number; if working.contains(d) { label } }
                    HStack(spacing: 5) { letter; number }
                    number
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 4)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(d.hu("MMMMd EEEE"))\(d == today ? ", ma" : "")")
                .accessibilityIdentifier("weekDay")
            }
        }
        .padding(.leading, gutter)
    }

    private func grid(size: CGSize) -> some View {
        let byDay = Dictionary(grouping: lessons) { $0.start.startOfDay }
        let span = DayGrid.layout(lessons).span
        let perHour = DayGrid.perHour(height: size.height - 14, span: span, least: least)
        let y = { (m: Int) in DayGrid.offset(m, top: span.lowerBound, perHour: perHour) }
        let column = (size.width - gutter) / CGFloat(max(days.count, 1))
        let x = { (d: Date) in gutter + column * CGFloat(days.firstIndex(of: d) ?? 0) }
        // a day longer than the screen opens at the time now (this week) instead of 8:00
        let opening = DayGrid.minute(TimetableNav.entryClock(now: Date()))
        let start = perHour <= least && days.contains(today) && span.contains(opening)
            ? Double(opening - span.lowerBound) / Double(span.upperBound - span.lowerBound) : 0
        return ScrollView(.vertical) {
            TimelineView(.everyMinute) { ctx in
                let clock = TimetableNav.entryClock(now: ctx.date), now = DayGrid.minute(clock)
                let nowShown = days.contains(today) && span.contains(now) && !lessons.isEmpty
                ZStack(alignment: .topLeading) {
                    ForEach(Array(stride(from: span.lowerBound, through: span.upperBound, by: 60)), id: \.self) { m in
                        Rectangle().fill(Color(.separator)).frame(width: size.width - gutter, height: 0.5).offset(x: gutter, y: y(m))
                        if !nowShown || abs(y(m) - y(now)) > 12 {
                            Text("\(m / 60)").font(.caption2.monospacedDigit()).foregroundStyle(.second)
                                .frame(width: gutter - 8, alignment: .trailing).offset(y: y(m) - 7)
                        }
                    }
                    if nowShown {  // under the lessons: it never crosses their text
                        Rectangle().fill(Color.primary.opacity(0.25)).frame(width: size.width - gutter, height: 1).offset(x: gutter, y: y(now))
                        Rectangle().fill(Color.accent).frame(width: column, height: 2).offset(x: x(today), y: y(now) - 0.5)
                    }
                    ForEach(days, id: \.self) { d in
                        let layout = DayGrid.layout(byDay[d] ?? [])
                        ForEach(layout.blocks, id: \.lesson.id) { b in
                            let lane = (column - 4) / CGFloat(b.lanes)
                            WeekBlock(block: b, group: layout.group(of: b.lesson.id),
                                      elapsed: d == today && now > b.from && now < b.to ? y(now) - y(b.from) : nil,
                                      test: tests.map { $0.contains(b.lesson.occurrence) }, open: open)
                                .frame(width: lane - 3, height: max(y(b.to) - y(b.from) - 2, 1))
                                .offset(x: x(d) + 2 + lane * CGFloat(b.lane), y: y(b.from) + 1)
                        }
                    }
                    if nowShown {
                        // sized by its text (large text too), centred on the line by a zero-height frame
                        Text(clock.time).font(.caption2.weight(.bold).monospacedDigit()).foregroundStyle(Color(.systemBackground))
                            .fixedSize().padding(.horizontal, 4).padding(.vertical, 1)
                            .background(Color.accent, in: Capsule())
                            .frame(width: gutter, height: 0, alignment: .trailing).offset(y: y(now))
                            .accessibilityHidden(true)
                    }
                }
                .frame(width: size.width, height: y(span.upperBound) + 8, alignment: .topLeading)
                .padding(.top, 6)
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .defaultScrollAnchor(UnitPoint(x: 0, y: start))
        .accessibilityIdentifier("weekGrid")
    }
}

/// A lesson in the week: subject and room. A tap lists it with the lessons sharing its time, with exact times.
private struct WeekBlock: View {
    let block: DayGrid.Block
    let group: [DayGrid.Block]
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
        Button { if test != nil && group.count == 1 { open(l) } else { showing = true } } label: {
            GeometryReader { geo in
                let narrow = geo.size.width < 60, short = geo.size.height < 30
                VStack(alignment: .leading, spacing: 0) {
                    if let test {
                        UprightLabel(lesson: l, room: room, test: test)
                    } else if short {
                        (Text(l.title).fontWeight(.semibold) + Text(narrow ? "" : room.map { " · \($0)" } ?? "").foregroundStyle(l.cancelled ? .primary : .secondary))
                            .font(.caption).lineLimit(1)
                    } else {
                        Text(l.title).font(narrow ? .caption2.weight(.semibold) : .caption.weight(.semibold)).lineLimit(2)
                        if !narrow, let room { Text(room).font(.caption2).foregroundStyle(l.cancelled ? .primary : .secondary).lineLimit(1) }
                    }
                }
                .strikethrough(l.cancelled)
                .foregroundStyle(l.cancelled ? Color.cancelled : .primary)
                .padding(.leading, 7).padding(.trailing, 3).padding(.top, short ? 1 : 3)
                .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
                .background(alignment: .leading) {
                    ZStack(alignment: .top) {
                        Rectangle().fill(l.cancelled ? Color.cancelled : l.substitute != nil ? Color.substituted : Color(.systemGray3))
                        if let elapsed { Rectangle().fill(Color.accent).frame(height: elapsed) }
                    }
                    .frame(width: 3)
                }
            }
            .background(theme.style.card)  // over the hour lines and the time now
            .clipShape(RoundedRectangle(cornerRadius: 6))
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
