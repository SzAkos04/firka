import WidgetKit
import SwiftUI

struct Entry: TimelineEntry {
    let date: Date
    let data: WidgetEntryData
}

struct Provider: TimelineProvider {
    private func data() -> WidgetData { WidgetData.decode(try? Data(contentsOf: Shared.widgetFile)) }

    private func entry(at now: Date, _ data: WidgetData) -> Entry { Entry(date: now, data: WidgetEntryData(data, at: now)) }

    /// The gallery's sample day (shown redacted while loading too): a lesson on, the next one after it.
    private func sample(_ now: Date) -> Entry {
        let s = WidgetLesson.snapshot([], isPreview: true, now: now)
        var e = WidgetEntryData(date: now, shown: .lessons(current: s.current, upcoming: s.upcoming))
        e.day = [s.current].compactMap { $0 } + s.upcoming
        return Entry(date: now, data: e)
    }

    func placeholder(in context: Context) -> Entry { sample(Date()) }

    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        let now = Date(), d = data()
        guard context.isPreview, d.lessons.isEmpty else { return completion(entry(at: now, d)) }
        completion(sample(now))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        let d = data()
        let now = Date()
        // A new entry at every lesson start/end so the widget flips without the app running, and at midnight:
        // what was loaded yesterday no longer says there's nothing left today. Countdowns are the system's own.
        let changes = (d.lessons.changeTimes(after: now) + [now.startOfDay.adding(days: 1)]).sorted().prefix(40)
        let entries = [entry(at: now, d)] + changes.map { entry(at: $0, d) }
        completion(Timeline(entries: entries, policy: .after(changes.last ?? now.addingTimeInterval(3600 * 6))))
    }
}

struct FamilyView: View {
    let entry: Entry
    @Environment(\.widgetFamily) private var family
    var body: some View { FirkaWidgetView(entry: entry.data, family: family) }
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
            let day: Date? = switch entry.data.shown {
            case .lessons(let c, let u): (c ?? u.first)?.start
            case .allHidden(let next): next?.start
            default: nil
            }
            FamilyView(entry: entry).containerBackground(.fill.tertiary, for: .widget)
                .widgetURL(day.map(Shared.timetableLink(for:)) ?? Shared.timetableLink)
        }
        .configurationDisplayName("Következő óra")
        .description("A mostani és a következő óráid.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular, .accessoryInline])
    }
}
