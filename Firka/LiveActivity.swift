import ActivityKit
import UIKit

/// Keeps today's lesson Live Activity in step with the timetable. Cheap to call often:
/// it only talks to ActivityKit when the headline lesson changes.
enum LessonLive {
    static var enabled: Bool { Pref.on(Pref.liveActivity) }

    @MainActor private static var queue: Task<Void, Never>?
    #if DEBUG
    /// Tests: the lessons each sync was given, in order.
    @MainActor static var asked: [[WidgetLesson]] = []
    #endif

    /// - canStart: iOS only lets an app start an activity while it's in the foreground.
    /// One at a time: two at once (a sync's and the app coming to the front) would both see none running and start two.
    @MainActor static func sync(_ all: [WidgetLesson], now: Date = Date(), canStart: Bool) async {
        #if DEBUG
        asked.append(all)
        #endif
        let account = AppStore.account
        let previous = queue
        let task = Task { @MainActor in
            await previous?.value
            guard AppStore.account == account else { return }
            await syncNow(all, now: now, canStart: canStart)
        }
        queue = task
        await task.value
    }

    /// Off the main actor (the queue keeps one at a time): an Activity isn't Sendable, so it stays where it's used.
    private static func syncNow(_ all: [WidgetLesson], now: Date, canStart: Bool) async {
        var lessons = all.filter { Calendar.hu.isDate($0.start, inSameDayAs: now) }
        #if DEBUG
        if ProcessInfo.processInfo.environment["FIRKA_ACTIVITY_DEMO"] != nil { lessons = demoDay(now) }
        #endif
        let running = Activity<LessonActivityAttributes>.activities

        // Nothing left today (or switched off): end what's running.
        guard enabled, let state = LessonActivityAttributes.ContentState(lessons: lessons, now: now, light: await phoneIsLight()) else {
            for a in running { await a.end(nil, dismissalPolicy: .immediate) }
            return
        }
        // Yesterday's activity, if the phone kept it: replace it.
        for a in running where !Calendar.hu.isDate(a.attributes.day, inSameDayAs: now) {
            await a.end(nil, dismissalPolicy: .immediate)
        }

        var staleDate = state.staleDate
        #if DEBUG
        // FIRKA_ACTIVITY_DEMO=stale: already out of date, to see the passive view without waiting for a lesson to end
        if ProcessInfo.processInfo.environment["FIRKA_ACTIVITY_DEMO"] == "stale" { staleDate = now.addingTimeInterval(-1) }
        #endif
        let lastEnd = state.held.map(\.end).max() ?? now
        let (shown, goes) = plan(state, now: now)
        let content = ActivityContent(state: shown, staleDate: staleDate)
        if let a = running.first(where: { Calendar.hu.isDate($0.attributes.day, inSameDayAs: now) }) {
            if a.activityState == .ended {
                // handed over already: only a new one (the app in front) can show a change
                if canStart, !a.content.state.sameContent(as: shown) {
                    await a.end(nil, dismissalPolicy: .immediate)
                    await start(content, now: now, goes: goes)
                }
            } else if canStart, needsRestart(started: a.attributes.started, lastEnd: lastEnd, now: now) {
                await a.end(nil, dismissalPolicy: .immediate)
                await start(content, now: now, goes: goes)
            } else if let goes {
                await a.end(content, dismissalPolicy: .after(goes))
            } else if !a.content.state.sameContent(as: shown) {
                await a.update(content)
            }
        } else if canStart, ActivityAuthorizationInfo().areActivitiesEnabled, shouldStart(lessons, now: now) {
            await start(content, now: now, goes: goes)
        }
    }

    private static func start(_ content: ActivityContent<LessonActivityAttributes.ContentState>, now: Date, goes: Date?) async {
        do {
            let a = try Activity.request(attributes: LessonActivityAttributes(day: now.startOfDay, started: now), content: content)
            log.info("live activity started: \(a.id, privacy: .public)")
            if let goes { await a.end(content, dismissalPolicy: .after(goes)) }
        } catch {
            log.error("live activity start failed: \(String(describing: error), privacy: .public)")
        }
    }

    /// What the activity shows, and when it goes by itself (nil: it stays live). Live or ended, the handed-over
    /// content: iOS doesn't mark a live one stale at the lesson's end (seen on the simulator), so without the app
    /// running then, its headline would stick at "MOST 0:00".
    static func plan(_ state: LessonActivityAttributes.ContentState, now: Date) -> (shown: LessonActivityAttributes.ContentState, goes: Date?) {
        let goes = removal(lastEnd: state.held.map(\.end).max() ?? now, now: now)
        return (handOver(state, goes: goes), goes)
    }

    /// When the activity can go by itself at the last lesson's end: iOS keeps an ended one on screen 4 hours at most,
    /// so only from 4 hours before. Ended, it stays up with its last content (going stale as usual) and needs no app
    /// to disappear; the app in front replaces it to show a change. nil: too early, it stays live.
    static func removal(lastEnd: Date, now: Date) -> Date? {
        lastEnd.timeIntervalSince(now) <= 4 * 3600 ? lastEnd : nil
    }

    /// What an activity shows when the app may not run again before it changes: the headline only while it stays
    /// right until the activity goes (a lesson in progress that ends no earlier than that); otherwise the day's bars,
    /// which fill themselves. A countdown past its lesson's end would read 0:00.
    static func handOver(_ state: LessonActivityAttributes.ContentState, goes: Date?) -> LessonActivityAttributes.ContentState {
        var s = state
        s.frozen = !(state.inLesson && goes.map { state.focused.end >= $0 } == true)
        return s
    }

    /// The phone's appearance, as the app's window sees it (the activity itself can't tell on the lock screen).
    @MainActor private static func phoneIsLight() -> Bool {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        return (scene?.traitCollection ?? UITraitCollection.current).userInterfaceStyle != .dark
    }

    /// iOS ends activities after 8 hours, so don't start long before the first held lesson.
    static func shouldStart(_ today: [WidgetLesson], now: Date) -> Bool {
        guard let first = today.first(where: { !$0.cancelled }) else { return false }
        return first.start.timeIntervalSince(now) < 2 * 3600
    }

    /// iOS ends an activity 8 hours after it started: one started early in the morning would go before the last
    /// lesson. Restart it (only the app in front can) when that keeps it longer by at least half an hour.
    static func needsRestart(started: Date?, lastEnd: Date, now: Date) -> Bool {
        guard let started else { return false }
        let cutoff = started.addingTimeInterval(8 * 3600)
        return cutoff < lastEnd && now.timeIntervalSince(started) >= 30 * 60
    }

    @MainActor static func enqueueEndAll() {
        let previous = queue
        queue = Task { @MainActor in
            await previous?.value
            for a in Activity<LessonActivityAttributes>.activities { await a.end(nil, dismissalPolicy: .immediate) }
        }
    }

    /// The next moment the headline changes (a lesson starts or ends), for scheduling a background refresh.
    static func nextChange(_ all: [WidgetLesson], after now: Date = Date()) -> Date? {
        all.changeTimes(after: now).first
    }

    #if DEBUG
    /// FIRKA_ACTIVITY_DEMO=1: a fake day around "now" (2nd lesson running), to see the activity on a weekend
    /// or in the simulator. FIRKA_ACTIVITY_DEMO=break: the same day during the break before the 3rd lesson.
    /// FIRKA_ACTIVITY_DEMO=stale: the first day, already out of date (the passive view). Run it after =1:
    /// iOS starts no activity that is out of date, it only updates a running one to it.
    /// FIRKA_ACTIVITY_DEMO=quick: one-minute lessons from launch on, to watch the lock screen go through lesson,
    /// break and the last lesson (and the activity go) without opening the app: a 1-minute lesson in progress, a
    /// 1-minute break, a 1-minute last lesson. quick-last: launched in the last lesson. quick-live: the same as
    /// quick and a lesson 5 hours later, so the activity stays live (not ended early).
    private static let demoAnchor = Date()
    private static func quickDay(_ mode: String) -> [WidgetLesson] {
        let a = demoAnchor.addingTimeInterval(mode == "quick-last" ? -120 : 0)
        var times = [(-30.0, 30.0), (90, 150)]
        if mode == "quick-live" { times.append((5 * 3600, 5 * 3600 + 2700)) }
        return times.enumerated().map { i, t in
            WidgetLesson(subject: ["Irodalom", "Német nyelv", "Testnevelés"][i], room: ["21", "7", "Tornaterem"][i],
                         start: a.addingTimeInterval(t.0), end: a.addingTimeInterval(t.1), number: i + 3, cancelled: false, substituted: false)
        }
    }

    private static func demoDay(_ now: Date) -> [WidgetLesson] {
        if let mode = ProcessInfo.processInfo.environment["FIRKA_ACTIVITY_DEMO"], mode.hasPrefix("quick") { return quickDay(mode) }
        let inBreak = ProcessInfo.processInfo.environment["FIRKA_ACTIVITY_DEMO"] == "break"
        let s = now.addingTimeInterval(inBreak ? -47 * 60 : -20 * 60)
        return [("Történelem", "21"), ("Matematika", "21"), ("Német 2", "7"), ("Testnevelés", "Tornaterem 2.")]
            .enumerated().map { i, x in
                let start = s.addingTimeInterval(Double(i - 1) * 55 * 60)
                return WidgetLesson(subject: x.0, room: x.1, start: start, end: start.addingTimeInterval(45 * 60),
                                    number: i + 1, cancelled: i == 3, substituted: false)
            }
    }
    #endif
}
