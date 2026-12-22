#if DEBUG
import SwiftUI
import WidgetKit

/// UI tests (FIRKA_WIDGET_GALLERY=<state>): the widget's and the Live Activity's own views (Shared/LessonViews.swift),
/// fed through the app's real path (Snapshot.widgetLessons → WidgetData → the entry), at a fixed time of a fictional
/// Monday: 3. cancelled (a free period), 5. substituted, 6. a long name without a room.
struct WidgetGallery: View {
    let state: String
    /// The real clock; tests give their own.
    var clock = Date()
    @Environment(\.colorScheme) private var scheme

    private static let times: [String: (Int, Int)] = ["before": (7, 40), "break": (8, 48), "lesson": (9, 20), "free": (10, 5),
                                                       "subst": (11, 50), "last": (12, 50), "after": (14, 10)]

    /// The countdowns and bars are the system's, against the real clock: the fictional day is moved so that its
    /// state's moment ("free" 10:05) is now (whole minutes), as on a phone at that time. Near Budapest's midnight that
    /// would carry its 7:40–14:15 into another day (#199): then it stays as it is, at its own moment, timers and all.
    private var moment: Date {
        let (h, m) = Self.times[state] ?? (9, 20)
        return clock.startOfDay.addingTimeInterval(Double(h * 3600 + m * 60))
    }
    private var shift: TimeInterval {
        let s: TimeInterval = (clock.timeIntervalSince(moment) / 60).rounded(.down) * 60
        let day = clock.startOfDay, edges: [TimeInterval] = [7 * 3600 + 40 * 60, 14 * 3600 + 15 * 60]
        return edges.allSatisfy { day.addingTimeInterval($0 + s).startOfDay == day } ? s : 0
    }
    var now: Date { moment.addingTimeInterval(shift) }

    /// The Live Activity's state now, as made from the day (the design); `activity` is what production hands iOS.
    func design(light: Bool = false) -> LessonActivityAttributes.ContentState? {
        LessonActivityAttributes.ContentState(lessons: data.lessons.filter { Calendar.hu.isDate($0.start, inSameDayAs: now) }, now: now, light: light)
    }
    /// What the phone shows (#188a): `LessonLive.plan`'s handed-over state, the day's bars until the last lesson.
    func activity(light: Bool = false) -> LessonActivityAttributes.ContentState? { design(light: light).map { LessonLive.plan($0, now: now).shown } }

    var data: WidgetData {
        let today = clock.startOfDay
        func l(_ id: String, _ n: Int, _ h: Int, _ m: Int, _ subject: String, _ room: String?, cancelled: Bool = false, sub: String? = nil, day: Date = today) -> Lesson {
            let start = day.addingTimeInterval(Double(h * 3600 + m * 60) + shift)
            return Lesson(id: id, start: start, end: start.addingTimeInterval(45 * 60), subject: Subject(id: subject, raw: subject), name: subject,
                          number: n, substitute: sub, room: room, cancelled: cancelled)
        }
        var s = Snapshot()
        s.lessons = [l("1", 1, 8, 0, "angol nyelv", "204"), l("2", 2, 8, 55, "matematika", "112"), l("3", 3, 9, 50, "történelem", "214", cancelled: true),
                     l("4", 4, 10, 45, "matematika", "112"), l("5", 5, 11, 40, "fizika", "128", sub: "Horváth Zsuzsa"),
                     l("6", 6, 12, 35, "mozgóképkultúra és médiaismeret", nil), l("7", 1, 8, 0, "magyar nyelv és irodalom", "101", day: today.adding(days: 1))]
        s.syncedWeeks = [today.startOfWeek, today.startOfWeek.adding(days: 7)]
        s.updated = state == "stale" ? today.adding(days: -1).addingTimeInterval(18 * 3600) : today.addingTimeInterval(7 * 3600)
        if state == "unknown" { return WidgetData(lessons: [], syncedWeeks: [], updated: nil) }
        if state == "noMore" { return WidgetData(lessons: [], syncedWeeks: s.syncedWeeks, updated: s.updated) }
        var d = s.widgetData
        if state == "hidden" { d.lessons = d.lessons.filter { $0.start.startOfDay != today }; d.hiddenDays = [today] }
        return d
    }

    /// README screenshots (FIRKA_GALLERY_CLEAN=1): what students get, without the state's name or the design-only view.
    private static let clean = ProcessInfo.processInfo.environment["FIRKA_GALLERY_CLEAN"] != nil || UserDefaults.standard.bool(forKey: "FIRKA_GALLERY_CLEAN")

    var body: some View {
        let d = data, entry = WidgetEntryData(d, at: now)
        ScrollView {
            VStack(alignment: .leading, spacing: Self.clean ? 7 : 14) {
                if !Self.clean { Text(state).font(.caption).foregroundStyle(.secondary).accessibilityIdentifier("galleryState") }
                HStack(spacing: 14) {
                    tile(.systemSmall, entry, width: 158, height: 158)
                    VStack(alignment: .leading, spacing: 10) {
                        FirkaWidgetView(entry: entry, family: .accessoryRectangular).foregroundStyle(.white)
                            .padding(8).frame(width: 170, height: 76).background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 16))
                        FirkaWidgetView(entry: entry, family: .accessoryInline).font(.subheadline.weight(.semibold)).lineLimit(1)
                    }
                }
                tile(.systemMedium, entry, width: 344, height: 158)
                if let shown = activity(light: scheme == .light), let design = design(light: scheme == .light) {
                    Text(Self.clean ? "Élő tevékenység" : "Élő tevékenység, ahogy a telefon mutatja").font(.caption).foregroundStyle(.secondary)
                    activityCard(shown).accessibilityIdentifier("galleryActivity")
                    if !Self.clean, shown.presentation(isStale: false) != design.presentation(isStale: false) {
                        // the approved view, which the lock screen can't keep right without the app running (#188a)
                        Text("Tervezet – élesben nem látszik: óra végén az iOS nem frissíti").font(.caption).foregroundStyle(.secondary)
                        activityCard(design).accessibilityIdentifier("galleryActivityDesign")
                    }
                } else {
                    Text("Nincs élő tevékenység: mára nincs több óra.").font(.caption).foregroundStyle(.secondary)
                }
                tile(.systemLarge, entry, width: 344, height: 354)
            }
            .padding(.horizontal, 20).padding(.vertical, Self.clean ? 4 : 20)  // README: every card whole on one screen (#211)
        }
        .background(Color(.systemGroupedBackground))
    }

    private func activityCard(_ state: LessonActivityAttributes.ContentState) -> some View {
        LockScreenLessons(state: state, stale: false).padding(16)
            .background(Color.liveCard(light: scheme == .light), in: RoundedRectangle(cornerRadius: 22))
    }

    private func tile(_ family: WidgetFamily, _ e: WidgetEntryData, width: CGFloat, height: CGFloat) -> some View {
        FirkaWidgetView(entry: e, family: family).padding(16)
            .frame(width: width, height: height)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22))
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("gallery-\(family)")
    }
}
#endif
