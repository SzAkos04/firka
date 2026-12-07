import Foundation
import BackgroundTasks

// MARK: - Background refresh

enum Background {
    /// "$(APP_ID).refresh", from Info.plist (BGTaskSchedulerPermittedIdentifiers), so the two can't drift apart.
    static let id = (Bundle.main.object(forInfoDictionaryKey: "BGTaskSchedulerPermittedIdentifiers") as? [String])?.first ?? ""

    static func register() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: id, using: nil) { task in
            nonisolated(unsafe) let task = task  // iOS hands it to this handler alone
            schedule()
            let work = Task {
                let ok = await run()
                task.setTaskCompleted(success: ok)
            }
            task.expirationHandler = { work.cancel() }
        }
    }

    static func schedule() {
        let r = BGAppRefreshTaskRequest(identifier: id)
        // iOS decides the real timing; ask for the next lesson change so the Live Activity headline keeps up
        let next = Snapshot.load().flatMap { LessonLive.nextChange($0.widgetLessons) }
        r.earliestBeginDate = min(next ?? .distantFuture, Date().addingTimeInterval(15 * 60))
        try? BGTaskScheduler.shared.submit(r)
    }

    /// One background refresh (internal for the tests): download, alert, save for the app and the widget.
    /// - serverSends: whether the owner's server announces the news (its health); the tests hold its answer.
    @MainActor static func run(serverSends: @Sendable () async -> Bool = { await ServerPush.servesNow() }) async -> Bool {
        UserDefaults.standard.set(Date(), forKey: Pref.lastBackgroundRun)
        let account = AppStore.account, order = SyncOrder.begin()
        guard let provider = AppStore.savedProvider(), let old = Snapshot.load() else { return false }
        do {
            var new = try await provider.fetch(old: old)
            let server = await serverSends()
            // From here to the notifications nothing waits, so no other sync can save in between: the snapshot
            // compared with is the last one whose news went out (or was on screen). Expired by iOS, after a logout,
            // another login (the same account's too) or a newer sync: no effect at all; a later sync announces it.
            guard !Task.isCancelled, account == AppStore.account, SyncOrder.accepts(order) else { return false }
            let disk = Snapshot.load()
            new.keepLocalState(previous: old, saved: disk)
            guard new.save() else { return false }
            SyncOrder.commit(order)
            Notifier.post(old: disk ?? old, new: new, server: server)
            await LessonLive.sync(new.widgetLessons, canStart: false)
            return true
        } catch {
            log.error("background refresh failed: \(String(describing: error), privacy: .public)")
            // offline too: the activity can still be handed over to go at the last lesson's end; with the newest
            // lessons kept, and only if no newer sync landed meanwhile (it set the activity itself) and iOS didn't expire it
            if !Task.isCancelled, account == AppStore.account, SyncOrder.accepts(order), let latest = Snapshot.load() {
                await LessonLive.sync(latest.widgetLessons, canStart: false)
            }
            return false
        }
    }
}
