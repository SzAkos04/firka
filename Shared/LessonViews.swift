import SwiftUI
import WidgetKit

// Package 4: the widget's and the Live Activity's views, in Shared so the app's debug gallery (FIRKA_WIDGET_GALLERY)
// renders exactly what the extension does. Countdowns and bars are the system's own (timer texts, progress views):
// nothing here polls.

extension Date {
    /// "aug. 2-ig" ("MMM"), "augusztus 1-jéig" ("MMMM"): the 1st is read "elsejéig" (#209).
    func until(month template: String) -> String {
        let d = Calendar.hu.component(.day, from: self)
        return "\(hu(template)) \(d)-\(d == 1 ? "jéig" : "ig")"
    }
}

extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }

    /// The same, never broken across two lines ("7-|es terem", "január |1.").
    var unbroken: String { replacingOccurrences(of: "-", with: "\u{2011}").replacingOccurrences(of: " ", with: "\u{00A0}") }

    /// #252 A room worth showing: nil when KRÉTA filled it with nothing but dashes or spaces.
    var knownRoom: String? { allSatisfy { $0.isWhitespace || "-\u{2010}\u{2011}\u{2012}–—―−".contains($0) } ? nil : self }

    /// "112-es terem", "128-as terem", "305-ös terem"; a named room as it is ("Tornaterem").
    var roomName: String {
        guard let n = Int(self), n >= 0 else { return self }
        let last = n % 10, tens = n % 100
        let suffix = last != 0 ? ["", "es", "es", "as", "es", "ös", "os", "es", "as", "es"][last]
            : tens != 0 ? ["", "es", "as", "as", "es", "es", "as", "es", "as", "es"][tens / 10]
            : n == 0 ? "s" : n % 1000 != 0 ? "as" : "es"
        return "\(self)-\(suffix) terem"
    }
}

/// What one widget timeline entry shows.
struct WidgetEntryData {
    var date: Date
    var shown: WidgetData.Shown
    /// The headline lesson's day, cancelled lessons too (the large widget's list and its changes).
    var day: [WidgetLesson] = []
    /// The first lesson of the day after the headline's, when known (the large widget's last line).
    var nextDayFirst: WidgetLesson?
    /// The data is from before today, or the shown lesson's week wasn't downloaded by the last sync (#188): its cached
    /// copy, said quietly.
    var stale = false
    /// The last day the downloaded timetable covers.
    var knownUntil: Date?

    init(_ data: WidgetData, at now: Date) {
        date = now
        shown = data.shown(at: now)
        knownUntil = data.syncedWeeks.max().map { $0.adding(days: 6) }
        let head: WidgetLesson? = switch shown { case .lessons(let c, let u): c ?? u.first; default: nil }
        // the sync's time is no proof that this lesson's week came with it (a failed week keeps its cached lessons)
        stale = (data.updated.map { $0 < now.startOfDay } ?? false) || (head.map { !data.syncedWeeks.contains($0.start.startOfWeek) } ?? false)
        if let head {
            day = data.lessons.filter { $0.start.startOfDay == head.start.startOfDay }
            nextDayFirst = data.lessons.first { $0.start.startOfDay > head.start.startOfDay && !$0.cancelled }
        }
    }

    init(date: Date, shown: WidgetData.Shown) { self.date = date; self.shown = shown }

    /// "Az órarended jan. 3-ig ismert."
    var knownLine: String? { knownUntil.map { "Az órarended \($0.until(month: "MMM").unbroken) ismert." } }
}

/// The headline: what's on, else where to go next, and why there's a wait (a break, a free period, before the day).
struct WidgetHeadline {
    enum Kind { case now, breakTime, freePeriod, firstOfDay, laterDay }
    var lesson: WidgetLesson
    var kind: Kind
    var label: String
    /// The held lesson after it ("Utána").
    var after: WidgetLesson?
    /// From before (`WidgetEntryData.stale`): nothing it can't know is said, no "last lesson", no free period.
    private var sure: Bool
    /// It's the day's last lesson, and the data can say so.
    var last: Bool { kind == .now && after == nil && sure }

    init?(_ e: WidgetEntryData) {
        guard case .lessons(let current, let upcoming) = e.shown, let l = current ?? upcoming.first else { return nil }
        lesson = l
        sure = !e.stale
        let today = l.start.startOfDay == e.date.startOfDay
        let heldBefore = e.day.contains { !$0.cancelled && $0.end <= l.start }
        if current != nil { kind = .now; label = "Most\(l.number.map { " · \($0). óra" } ?? "")" }
        else if !today { kind = .laterDay; label = Calendar.hu.isDate(l.start, inSameDayAs: e.date.adding(days: 1)) ? "Holnap" : l.start.hu("EEEE").capitalizedFirst }
        else if !heldBefore { kind = .firstOfDay; label = "Első óra" }
        else if l.freeBefore == true && sure { kind = .freePeriod; label = "Lyukasóra" }
        else { kind = .breakTime; label = "Szünet" }
        after = e.day.firstIndex(of: l).flatMap { e.day.after($0, at: e.date) }
    }

    /// Held lessons left today from the headline on, and when the last one ends.
    static func rest(_ e: WidgetEntryData) -> (count: Int, end: Date)? {
        let held = e.day.filter { !$0.cancelled && $0.end > e.date }
        guard let last = held.max(by: { $0.end < $1.end }), !held.isEmpty else { return nil }
        return (held.count, last.end)
    }
}

struct FirkaWidgetView: View {
    let entry: WidgetEntryData
    let family: WidgetFamily

    var body: some View {
        content.dynamicTypeSize(...DynamicTypeSize.xxLarge)  // a fixed frame: grows up to what still fits
    }

    @ViewBuilder private var content: some View {
        if let h = WidgetHeadline(entry) {
            switch family {
            case .accessoryInline: entry.stale ? Text("\(Image(systemName: "clock.arrow.circlepath")) \(inline(h))") : Text(inline(h))
            case .accessoryRectangular: rectangular(h)
            case .systemSmall: small(h)
            case .systemMedium: medium(h)
            default: large(h)
            }
        } else {
            empty
        }
    }

    // MARK: Lock screen

    private func inline(_ h: WidgetHeadline) -> String {
        let l = h.lesson
        return h.kind == .now ? [l.room, l.subject, "\(l.end.time)-ig"].compactMap { $0 }.joined(separator: " · ")
            : "\(l.start.time) \(l.subject)" + (l.room.map { " · \($0)" } ?? "")
    }

    private func rectangular(_ h: WidgetHeadline) -> some View {
        let l = h.lesson
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) {
                Text(h.kind == .laterDay ? "\(h.label) \(l.start.time)" : h.kind == .now ? l.number.map { "\($0). óra" } ?? "Most" : h.label)
                if h.kind != .laterDay { countdown(h).monospacedDigit() }
                if entry.stale { Image(systemName: "clock.arrow.circlepath").accessibilityLabel("Korábbi adat") }
            }
            .font(.caption)
            Text([l.room, l.subject].compactMap { $0 }.joined(separator: " · ")).font(.headline).lineLimit(1).widgetAccentable()
            Text(h.kind == .now ? "\(l.end.time)-kor vége" : "\(l.start.time)–\(l.end.time)").font(.caption).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Home screen

    /// In a lesson the time left matters most; before one, the room and the subject.
    private func small(_ h: WidgetHeadline) -> some View {
        let l = h.lesson
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                label(h.label)
                Spacer(minLength: 2)
                if entry.stale { staleMark }
            }
            if h.kind == .now {
                Text(l.subject).font(.headline).lineLimit(2).foregroundStyle(l.substituted ? Color.substituted : .primary)
                if let line = l.room?.roomName ?? (l.substituted ? "helyettesítés" : nil) {
                    Text(line).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
                countdown(h).font(.system(.title2, design: .rounded).weight(.semibold).monospacedDigit()).lineLimit(1).minimumScaleFactor(0.6)
                Text("\(l.end.time)-kor vége").font(.caption2).foregroundStyle(.secondary)
            } else {
                Spacer(minLength: 0)
                if let room = l.room {
                    HStack(spacing: 4) {
                        Image(systemName: "door.left.hand.open").font(.subheadline).foregroundStyle(.secondary)
                        Text(room).font(.system(size: room.count > 4 ? 22 : 34, weight: .bold, design: .rounded)).lineLimit(1).minimumScaleFactor(0.5)
                    }
                }
                Text(l.subject).font(l.room == nil ? .title3.bold() : .headline).lineLimit(2)
                    .foregroundStyle(l.substituted ? Color.substituted : .primary)
                HStack(spacing: 4) {
                    Text([l.number.map { "\($0). óra" }, l.start.time].compactMap { $0 }.joined(separator: " · "))
                    if h.kind == .breakTime || h.kind == .freePeriod { Text("·"); countdown(h).monospacedDigit() }
                }
                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// The day's progress and what comes after.
    private func medium(_ h: WidgetHeadline) -> some View {
        let l = h.lesson, rest = WidgetHeadline.rest(entry), after = h.after
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                label(h.label)
                Spacer(minLength: 4)
                if entry.stale { staleMark } else if let rest, h.kind != .laterDay {
                    Text("\(rest.count) óra van hátra · \(rest.end.time)-ig").font(.caption2).foregroundStyle(.secondary)
                }
            }
            HStack(alignment: .lastTextBaseline, spacing: 10) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(l.subject).font(.title3.weight(.semibold)).lineLimit(1).foregroundStyle(l.substituted ? Color.substituted : .primary)
                    Text(details(l, kind: h.kind)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 4)
                if h.kind != .laterDay {
                    countdown(h).font(.system(.title, design: .rounded).weight(.semibold).monospacedDigit()).lineLimit(1).minimumScaleFactor(0.6)
                        .frame(maxWidth: 110, alignment: .trailing)
                }
            }
            Spacer(minLength: 0)
            if h.kind != .laterDay { DayBars(lessons: entry.day, numbers: false) }
            if let after, h.kind != .laterDay {
                HStack(spacing: 6) {
                    Text("UTÁNA").font(.caption2.bold()).foregroundStyle(.secondary)
                    Text(after.subject).font(.caption.weight(.semibold)).lineLimit(1)
                    Spacer(minLength: 4)
                    Text([after.start.time, after.room].compactMap { $0 }.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
                }
            } else if h.last {
                Text("Ez a mai utolsó óra").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    /// The rest of the day, its changes said once at the top.
    private func large(_ h: WidgetHeadline) -> some View {
        let l = h.lesson, rest = WidgetHeadline.rest(entry)
        let rows = entry.day.filter { $0.end > entry.date }.prefix(7)
        let cancelled = entry.day.filter { $0.cancelled && $0.end > entry.date }.count, subst = entry.day.filter { $0.substituted && !$0.cancelled && $0.end > entry.date }.count
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                label(h.label)
                Spacer(minLength: 4)
                if entry.stale { staleMark } else if let rest, h.kind != .laterDay {
                    Text("\(rest.count) óra van hátra · \(rest.end.time)-ig").font(.caption2).foregroundStyle(.secondary)
                }
            }
            HStack(alignment: .lastTextBaseline, spacing: 10) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(l.subject).font(.title3.weight(.semibold)).lineLimit(1).foregroundStyle(l.substituted ? Color.substituted : .primary)
                    Text(details(l, kind: h.kind)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 4)
                if h.kind != .laterDay {
                    countdown(h).font(.system(.title, design: .rounded).weight(.semibold).monospacedDigit()).lineLimit(1).minimumScaleFactor(0.6)
                        .frame(maxWidth: 110, alignment: .trailing)
                }
            }
            if h.kind != .laterDay { DayBars(lessons: entry.day, numbers: false).padding(.vertical, 2) }
            if h.kind != .laterDay, cancelled + subst > 0 {
                Text([cancelled > 0 ? "\(cancelled) elmarad" : nil, subst > 0 ? "\(subst) helyettesítés" : nil].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(cancelled > 0 ? Color.cancelled : Color.substituted)
            }
            Divider()
            ForEach(Array(rows), id: \.self) { r in
                let on = r == l && h.kind == .now
                HStack(spacing: 8) {
                    Text(r.number.map(String.init) ?? "").font(.caption.weight(.semibold).monospacedDigit()).frame(width: 16, alignment: .trailing)
                        .foregroundStyle(on ? Color.liveAccent : .secondary)
                    Text(r.subject).font(.subheadline.weight(on ? .semibold : .regular)).lineLimit(1).strikethrough(r.cancelled)
                        .foregroundStyle(r.cancelled ? Color.cancelled : r.substituted ? Color.substituted : .primary)
                    Spacer(minLength: 4)
                    Text(r.cancelled ? "elmarad" : r.substituted ? (r.substitute ?? "helyettes") : (r.room ?? "")).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    Text(r.start.time).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
            if let f = entry.nextDayFirst, rows.count < 6, h.kind != .laterDay, rest != nil {
                Text("\(dayWord(f.start)) \(f.start.time)-tól · \(f.subject)" + (f.room.map { " · \($0)" } ?? ""))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
        }
    }

    // MARK: Without a lesson to show

    private var empty: some View {
        let (symbol, title, detail): (String, String, String?) = switch entry.shown {
        case .unknown: ("arrow.clockwise", "Nincs friss órarend", "Nyisd meg a Firkát")
        case .allHidden(let next): ("eye.slash", "A mai óráidat elrejtetted", next.map { "\(dayWord($0.start)) \($0.start.time) · \($0.subject)" })
        default: ("sun.max.fill", "Nincs több ismert órád", entry.knownLine)
        }
        return Group {
            if family == .accessoryInline { Text(title) }
            else if family == .accessoryRectangular {
                VStack(alignment: .leading) { Text(title).font(.headline).lineLimit(2); if let detail { Text(detail).font(.caption).lineLimit(1) } }
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    Image(systemName: symbol).font(.title2).foregroundStyle(symbol == "sun.max.fill" ? Color.yellow : Color.secondary)
                    Text(title).font(.headline).lineLimit(3)
                    if let detail { Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(3) }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            }
        }
    }

    // MARK: Parts

    private func label(_ s: String) -> some View {
        Text(s.uppercased()).font(.caption2.bold()).foregroundStyle(Color.liveAccent).lineLimit(1).widgetAccentable()
    }

    private var staleMark: some View {
        Label("korábbi adat", systemImage: "clock.arrow.circlepath").labelStyle(.iconOnly).font(.caption2).foregroundStyle(.secondary)
            .accessibilityLabel("Korábbi adat")
    }

    private func countdown(_ h: WidgetHeadline) -> Text {
        h.kind == .now ? Text(timerInterval: h.lesson.start...h.lesson.end, countsDown: true)
            : Text(timerInterval: entry.date...max(h.lesson.start, entry.date), countsDown: true)
    }

    private func details(_ l: WidgetLesson, kind: WidgetHeadline.Kind) -> String {
        // a substitution says who instead of the time (the countdown has that)
        [l.room?.roomName ?? "terem nincs megadva",
         l.substituted ? (l.substitute.map { "helyettes: \($0)" } ?? "helyettesítés") : kind == .now ? "\(l.end.time)-kor vége" : "kezdés \(l.start.time)"]
            .joined(separator: " · ")
    }

    private func dayWord(_ d: Date) -> String {
        Calendar.hu.isDate(d, inSameDayAs: entry.date.adding(days: 1)) ? "Holnap" : d.hu("EEEE").capitalizedFirst
    }
}

// MARK: - Live Activity (concept C, with concept B's day bars in a break)

struct LockScreenLessons: View {
    let state: LessonActivityAttributes.ContentState
    /// iOS's own mark (`isStale`); a handed-over state is drawn as the day by itself.
    let stale: Bool

    var body: some View {
        content.dynamicTypeSize(...DynamicTypeSize.xxLarge)  // the lock screen's card has a fixed height
    }

    @ViewBuilder private var content: some View {
        switch state.presentation(isStale: stale) {
        case .day: PassiveDay(state: state)
        case .lesson: NowAndNext(state: state)
        case .room: GoToRoom(state: state)
        }
    }
}

/// In a lesson: how long it lasts, and what comes after it (and where); the last one says so instead.
struct NowAndNext: View {
    let state: LessonActivityAttributes.ContentState

    var body: some View {
        let l = state.focused
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(([state.last ? "UTOLSÓ ÓRA" : "MOST"] + [l.number.map { "\($0). óra" }].compactMap { $0 }).joined(separator: " · ").uppercased())
                        .font(.caption2.bold()).foregroundStyle(Color.liveAccent)
                    Text(l.subject).font(.headline).lineLimit(1)
                }
                Spacer()
                Countdown(state: state)
                    .font(.title2.weight(.semibold).monospacedDigit())
                    .multilineTextAlignment(.trailing)
            }
            HStack {
                if let room = l.room { Label(room.roomName, systemImage: "door.left.hand.open").lineLimit(1) }
                if l.substituted { Text(l.substitute.map { "helyettes: \($0)" } ?? "helyettesítés").foregroundStyle(Color.liveSubstituted).lineLimit(1) }
                Spacer()
                Text("\(l.end.time)-kor vége")
            }
            .font(.caption).foregroundStyle(.secondary)
            LessonBar(lesson: l).frame(height: 5)
            if let n = state.next {
                Divider()
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("UTÁNA").font(.caption2.bold()).foregroundStyle(.secondary)
                    Text(n.subject).font(.subheadline.weight(.semibold)).lineLimit(1)
                    if let room = n.room { Text("· \(room)").font(.subheadline).foregroundStyle(.secondary).lineLimit(1) }
                    Spacer(minLength: 4)
                    Text(n.start.time).font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                }
                if n.freeBefore == true { Text("Előtte lyukasóra").font(.caption).foregroundStyle(.secondary) }
            }
        }
    }
}

/// In a break, a free period or before the first lesson: where to go, big, and the day's bars.
struct GoToRoom: View {
    let state: LessonActivityAttributes.ContentState

    var body: some View {
        let l = state.focused
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(state.freePeriod ? "LYUKASÓRA" : state.inBreak ? "SZÜNET" : "KÖVETKEZŐ").font(.caption2.bold()).foregroundStyle(Color.liveAccent)
                Spacer()
                Countdown(state: state).font(.title3.weight(.semibold).monospacedDigit()).multilineTextAlignment(.trailing)
            }
            HStack(alignment: .center, spacing: 12) {
                if let room = l.room {
                    Image(systemName: "door.left.hand.open").font(.title3).foregroundStyle(.secondary)  // "terem", for any room name
                    Text(room)
                        .font(.system(size: 34, weight: .bold, design: .rounded))
                        .lineLimit(1).minimumScaleFactor(0.5)
                        .frame(maxWidth: 170, alignment: .leading)
                        .fixedSize(horizontal: true, vertical: false)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(l.subject).font(l.room == nil ? .title3.bold() : .headline).lineLimit(1)
                    Text(([l.number.map { "\($0). óra" }, "kezdés \(l.start.time)"].compactMap { $0 }
                          + (l.substituted ? [l.substitute.map { "helyettes: \($0)" } ?? "helyettesítés"] : [])).joined(separator: " · "))
                        .font(.caption).foregroundStyle(l.substituted ? Color.liveSubstituted : .secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            DayBars(lessons: state.lessons)
        }
    }
}

/// Counts down to the end of the lesson, or to the start of the next one during a break.
struct Countdown: View {
    let state: LessonActivityAttributes.ContentState

    var body: some View {
        let l = state.focused
        if state.inLesson {
            Text(timerInterval: l.start...l.end, countsDown: true)
        } else {
            Text(timerInterval: state.since...max(l.start, state.since), countsDown: true)
        }
    }
}

/// One thin bar per lesson, each filling itself. Shown when the app hasn't run since the headline went stale:
/// the filling bar is the lesson in progress, with its room underneath.
struct PassiveDay: View {
    let state: LessonActivityAttributes.ContentState

    var body: some View {
        let held = state.held
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text("Mai órák").font(.headline)
                Spacer()
                if let first = held.first, let last = held.max(by: { $0.end < $1.end }) {
                    Text("\(first.start.time) – \(last.end.time) · \(held.count) óra")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            HStack(alignment: .top, spacing: 4) {
                ForEach(state.lessons, id: \.self) { l in
                    let dim = l.cancelled ? AnyShapeStyle(Color.red.opacity(0.8)) : AnyShapeStyle(.secondary)
                    VStack(spacing: 3) {
                        Text(l.number.map(String.init) ?? "").font(.caption2.monospacedDigit()).foregroundStyle(dim)
                        Text(l.shortSubject).font(.caption2.weight(.semibold)).strikethrough(l.cancelled)
                            .foregroundStyle(l.cancelled ? dim : l.substituted ? AnyShapeStyle(Color.liveSubstituted) : AnyShapeStyle(.primary))
                        Group {
                            if l.cancelled { Capsule().fill(Color.red.opacity(0.5)) } else { LessonBar(lesson: l) }
                        }
                        .frame(height: 5)
                        Text(l.cancelled ? "elmarad" : l.room ?? "").font(.caption2).foregroundStyle(dim)
                    }
                    .lineLimit(1).minimumScaleFactor(0.6)
                    .frame(maxWidth: .infinity)
                }
            }
        }
    }
}

/// One bar per lesson of the day, each filling itself (cancelled: red); its number under it.
struct DayBars: View {
    let lessons: [WidgetLesson]
    var numbers = true

    var body: some View {
        HStack(spacing: 4) {
            ForEach(lessons, id: \.self) { l in
                VStack(spacing: 3) {
                    Group {
                        if l.cancelled {
                            Capsule().fill(Color.red.opacity(0.5))  // red like a cancelled lesson in the timetable
                        } else {
                            LessonBar(lesson: l)
                        }
                    }
                    .frame(height: 5)  // same height for both, so the numbers line up
                    if numbers {
                        Text(l.number.map(String.init) ?? "")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(l.cancelled ? AnyShapeStyle(Color.red.opacity(0.8)) : AnyShapeStyle(.secondary))
                            .strikethrough(l.cancelled)
                    }
                }
            }
        }
    }
}

/// A lesson's bar, filling itself. The system track is near black on the dark card and its bar thinner than ours,
/// so ours sits underneath and the system bar is stretched and clipped to cover it.
struct LessonBar: View {
    let lesson: WidgetLesson

    var body: some View {
        if lesson.start < lesson.end {
            Capsule().fill(Color.liveTrack)
            .overlay {
                ProgressView(timerInterval: lesson.start...lesson.end, countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() }
                    .progressViewStyle(.linear)
                    .tint(Color.liveAccent)
                    .scaleEffect(x: 1, y: 4)
            }
            .clipShape(Capsule())
        }
    }
}
