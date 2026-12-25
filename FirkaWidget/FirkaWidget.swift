import WidgetKit
import SwiftUI

extension WidgetEntryData: TimelineEntry {}

struct Provider: TimelineProvider {
    private func data() -> WidgetData { WidgetData.decode(try? Data(contentsOf: Shared.widgetFile)) }

    /// The gallery's sample day (shown redacted while loading too).
    private func sample(_ now: Date) -> WidgetEntryData {
        let day = WidgetLesson.sample(at: now)
        var e = WidgetEntryData(date: now, shown: .lessons(current: day[0], upcoming: [day[1]]))
        e.day = day
        return e
    }

    func placeholder(in context: Context) -> WidgetEntryData { sample(Date()) }

    func getSnapshot(in context: Context, completion: @escaping (WidgetEntryData) -> Void) {
        let now = Date(), d = data()
        guard context.isPreview, d.lessons.isEmpty else { return completion(WidgetEntryData(d, at: now)) }
        completion(sample(now))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<WidgetEntryData>) -> Void) {
        let d = data()
        let now = Date()
        // A new entry at every lesson start/end so the widget flips without the app running, and at every midnight:
        // what was loaded yesterday no longer says there's nothing left today. Countdowns are the system's own.
        let changes = d.entryTimes(after: now)
        let entries = ([now] + changes).map { WidgetEntryData(d, at: $0) }
        completion(Timeline(entries: entries, policy: .after(changes.last ?? now.addingTimeInterval(3600 * 6))))
    }
}

struct FamilyView: View {
    let entry: WidgetEntryData
    @Environment(\.widgetFamily) private var family
    var body: some View { FirkaWidgetView(entry: entry, family: family) }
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
            let day: Date? = switch entry.shown {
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
