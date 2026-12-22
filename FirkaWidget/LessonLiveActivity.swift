import ActivityKit
import SwiftUI
import WidgetKit

// The views are in Shared/LessonViews.swift (the app's debug gallery renders the same ones).
struct LessonLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: LessonActivityAttributes.self) { ctx in
            // The lock screen hands the activity "dark" whatever the phone's mode: the app passes the real one.
            LockScreenLessons(state: ctx.state, stale: ctx.isStale)
                .padding(16)
                .environment(\.colorScheme, ctx.state.light ? .light : .dark)
                .activityBackgroundTint(Color.liveCard(light: ctx.state.light))
                .widgetURL(Shared.timetableLink(for: ctx.attributes.day))
        } dynamicIsland: { ctx in
            // the same decision as the lock screen (#188a): handed over or out of date, only the day, nothing lesson-bound
            let s = ctx.state, l = s.focused, shown = s.presentation(isStale: ctx.isStale)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    if shown == .day {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("MAI ÓRÁK").font(.caption2.bold()).foregroundStyle(Color.liveAccent)
                            if let first = s.held.first, let last = s.held.max(by: { $0.end < $1.end }) {
                                Text("\(first.start.time) – \(last.end.time) · \(s.held.count) óra").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                        }
                    } else {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(s.inLesson ? (s.last ? "UTOLSÓ ÓRA" : "MOST") : s.freePeriod ? "LYUKASÓRA" : s.inBreak ? "SZÜNET" : "KÖVETKEZŐ")
                                .font(.caption2.bold()).foregroundStyle(Color.liveAccent)
                            Text(l.subject).font(.headline).lineLimit(1)
                            Text([l.room?.roomName, l.substituted ? (l.substitute.map { "helyettes: \($0)" } ?? "helyettesítés") : nil]
                                .compactMap { $0 }.joined(separator: " · "))
                                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    if shown != .day { Countdown(state: s).font(.title2.weight(.semibold).monospacedDigit()).multilineTextAlignment(.trailing) }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 6) {
                        DayBars(lessons: s.lessons)
                        if shown == .lesson, let n = s.next {
                            Text("Utána: \(n.subject)\(n.room.map { " · \($0)" } ?? "") · \(n.start.time)").font(.caption).lineLimit(1)
                        }
                    }
                }
            } compactLeading: {
                // in a lesson its number; before one, the room to go to; the day alone: its symbol
                if shown == .day {
                    Image(systemName: "calendar").foregroundStyle(Color.liveAccent)
                } else if s.inLesson || l.room == nil {
                    Text(l.number.map { "\($0)." } ?? "•").foregroundStyle(Color.liveAccent)
                } else {
                    Label(l.room!, systemImage: "door.left.hand.open").labelStyle(.titleAndIcon).font(.caption.weight(.semibold))
                        .foregroundStyle(Color.liveAccent).lineLimit(1)
                }
            } compactTrailing: {
                if shown == .day {
                    Text("\(s.held.count) óra").font(.caption.weight(.semibold))
                } else {
                    Countdown(state: s).monospacedDigit().frame(maxWidth: 52)
                }
            } minimal: {
                if shown == .day {
                    Image(systemName: "calendar").foregroundStyle(Color.liveAccent)
                } else if !s.inLesson, let room = l.room, room.count <= 3 {
                    Text(room).font(.caption2.weight(.bold)).foregroundStyle(Color.liveAccent)
                } else {
                    Text(l.number.map(String.init) ?? "•").font(.caption.weight(.bold)).foregroundStyle(Color.liveAccent)
                }
            }
            .widgetURL(Shared.timetableLink(for: ctx.attributes.day))
        }
    }
}
