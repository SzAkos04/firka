import WidgetKit
import SwiftUI

struct Entry: TimelineEntry {
    let date: Date
    let current: WidgetLesson?
    let upcoming: [WidgetLesson]  // later lessons on the same day as the first one shown
    /// With no lesson to show: whether the timetable is known to have none (else it never loaded, partly, or is old).
    var known = true
}

struct Provider: TimelineProvider {
    private func data() -> WidgetData { WidgetData.decode(try? Data(contentsOf: Shared.widgetFile)) }

    private func entry(at now: Date, _ data: WidgetData) -> Entry {
        switch data.shown(at: now) {
        case .lessons(let current, let upcoming): Entry(date: now, current: current, upcoming: upcoming)
        case .noMore: Entry(date: now, current: nil, upcoming: [])
        case .unknown: Entry(date: now, current: nil, upcoming: [], known: false)
        }
    }

    func placeholder(in context: Context) -> Entry {
        let s = WidgetLesson.snapshot([], isPreview: true, now: Date())  // iOS shows it redacted while loading
        return Entry(date: Date(), current: s.current, upcoming: s.upcoming)
    }

    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        let now = Date(), d = data()
        guard context.isPreview, d.lessons.isEmpty else { return completion(entry(at: now, d)) }
        let s = WidgetLesson.snapshot([], isPreview: true, now: now)  // the gallery: sample lessons
        completion(Entry(date: now, current: s.current, upcoming: s.upcoming))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        let d = data()
        let now = Date()
        // A new entry at every lesson start/end so the widget flips without the app running, and at midnight:
        // what was loaded yesterday no longer says there's nothing left today.
        let changes = (d.lessons.changeTimes(after: now) + [now.startOfDay.adding(days: 1)]).sorted().prefix(40)
        let entries = [entry(at: now, d)] + changes.map { entry(at: $0, d) }
        completion(Timeline(entries: entries, policy: .after(changes.last ?? now.addingTimeInterval(3600 * 6))))
    }
}

struct FirkaWidgetView: View {
    let entry: Entry
    @Environment(\.widgetFamily) private var family

    private var main: WidgetLesson? { entry.current ?? entry.upcoming.first }
    private var later: [WidgetLesson] { entry.current == nil ? Array(entry.upcoming.dropFirst()) : entry.upcoming }

    var body: some View {
        switch family {
        case .accessoryInline:
            if let m = main { Text("\(m.start.time) \(m.subject)") } else { Text(entry.known ? "Nincs több óra" : "Nyisd meg a Firkát") }
        case .accessoryRectangular:
            if let m = main {
                VStack(alignment: .leading) {
                    Text(entry.current != nil ? "Most" : m.start.hu("EEEE HH:mm")).font(.caption2)
                    Text(m.subject).font(.headline).widgetAccentable()
                    Text([m.room, "\(m.start.time)–\(m.end.time)"].compactMap { $0 }.joined(separator: " · ")).font(.caption)
                }
            } else if entry.known { Text("Nincs több óra") } else {
                VStack(alignment: .leading) {
                    Text("Nincs friss órarend").font(.headline)
                    Text("Nyisd meg a Firkát").font(.caption)
                }
            }
        default:
            if let m = main {
                VStack(alignment: .leading, spacing: 4) {
                    Text(entry.current != nil ? "MOST" : m.start.startOfDay == entry.date.startOfDay ? "KÖVETKEZŐ" : m.start.hu("EEEE").uppercased())
                        .font(.caption2.bold()).foregroundStyle(Color(light: 0x3A7A0C, dark: 0xA7DC22))  // same sage as the app accent
                    Text(m.subject).font(.headline).lineLimit(2)
                        .foregroundStyle(m.substituted ? .orange : .primary)
                    Text([m.room, "\(m.start.time)–\(m.end.time)"].compactMap { $0 }.joined(separator: " · "))
                        .font(.caption).foregroundStyle(.secondary)
                    if entry.current != nil {
                        Text(timerInterval: m.start...m.end, countsDown: true).font(.caption.monospacedDigit())
                    }
                    if family != .systemSmall || entry.current == nil {
                        Divider()
                        ForEach(later.prefix(family == .systemSmall ? 1 : family == .systemMedium ? 2 : 6), id: \.self) { l in
                            HStack {
                                Text(l.number.map { "\($0)." } ?? "").frame(width: 20, alignment: .leading)
                                Text(l.subject).lineLimit(1)
                                Spacer()
                                Text(l.start.time).foregroundStyle(.secondary)
                            }
                            .font(.caption)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else if entry.known {
                VStack {
                    Image(systemName: "sun.max.fill").font(.title).foregroundStyle(.yellow)
                    Text("Nincs több óra").font(.caption)
                }
            } else {
                // never loaded, partly, or old: not a free day the widget can vouch for
                VStack(spacing: 4) {
                    Image(systemName: "arrow.clockwise").font(.title2).foregroundStyle(.secondary)
                    Text("Nincs friss órarend").font(.caption.bold())
                    Text("Nyisd meg a Firkát").font(.caption2).foregroundStyle(.secondary)
                }
                .multilineTextAlignment(.center)
            }
        }
    }
}

@main
struct FirkaWidgets: WidgetBundle {
    var body: some Widget {
        FirkaWidget()
        LessonLiveActivity()
    }
}

struct FirkaWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "FirkaNextLesson", provider: Provider()) { entry in
            let day = (entry.current ?? entry.upcoming.first)?.start
            FirkaWidgetView(entry: entry).containerBackground(.fill.tertiary, for: .widget)
                .widgetURL(day.map(Shared.timetableLink(for:)) ?? Shared.timetableLink)
        }
        .configurationDisplayName("Következő óra")
        .description("A mostani és a következő óráid.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular, .accessoryInline])
    }
}
