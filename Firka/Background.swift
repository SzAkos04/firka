import UIKit
import BackgroundTasks

// MARK: - Background refresh

enum Background {
    /// "$(APP_ID).refresh", from Info.plist (BGTaskSchedulerPermittedIdentifiers), so the two can't drift apart.
    static let id = (Bundle.main.object(forInfoDictionaryKey: "BGTaskSchedulerPermittedIdentifiers") as? [String])?.first ?? ""

    /// Whether the app has been left; a var so the tests can say so.
    @MainActor static var away: () -> Bool = { UIApplication.shared.applicationState == .background }

    static func register() {
        // on the main queue: scheduling reads the hidden lessons and renames the UI edits (not thread-safe)
        BGTaskScheduler.shared.register(forTaskWithIdentifier: id, using: .main) { task in
            nonisolated(unsafe) let task = task  // iOS hands it to this handler alone
            MainActor.assumeIsolated { schedule() }
            let work = Task {
                let ok = await run()
                task.setTaskCompleted(success: ok)
            }
            task.expirationHandler = { work.cancel() }
        }
    }

    #if DEBUG
    /// Tests: whether the last schedule() ran on the main thread (it reads the UI's hidden lessons and renames).
    @MainActor static var lastScheduleOnMain: Bool?
    /// ...and the earliest time it asked for.
    @MainActor static var lastRequested: Date?
    #endif

    /// - data: what the open app shows, not to read the saved file again as it closes; nil: that file.
    @MainActor static func schedule(_ data: Snapshot? = nil) {
        #if DEBUG
        lastScheduleOnMain = Thread.isMainThread
        #endif
        let r = BGAppRefreshTaskRequest(identifier: id)
        // iOS decides the real timing; ask for the next lesson change so the Live Activity headline keeps up
        let next = (data ?? Snapshot.load()).flatMap { LessonLive.nextChange($0.widgetLessons) }
        r.earliestBeginDate = min(next ?? .distantFuture, Date().addingTimeInterval(15 * 60))
        #if DEBUG
        lastRequested = r.earliestBeginDate
        #endif
        do { try BGTaskScheduler.shared.submit(r) } catch { log.error("background refresh not scheduled: \(logSummary(error), privacy: .public)") }
    }

    /// One background refresh (internal for the tests): download, alert, save for the app and the widget.
    /// - serverSends: whether the owner's server announces the news (its health); the tests hold its answer.
    @MainActor static func run(serverSends: @Sendable () async -> Bool = { await ServerPush.servesNow() }) async -> Bool {
        // settings that can't be read (a process begun before the phone's first unlock) aren't written to: they would look read.
        // A change of account cut short is finished first, in a process no one has opened yet
        guard UserDefaults.standard.object(forKey: Pref.installed) != nil, Accounts.settle() else { return false }
        UserDefaults.standard.set(Date(), forKey: Pref.lastBackgroundRun)
        let account = AppStore.account, order = SyncOrder.begin()
        let file = Snapshot.stamp
        guard let provider = AppStore.savedProvider(), let old = Snapshot.load() else { return false }
        do {
            var new = try await provider.fetch(old: old)
            let server = await serverSends()
            // Nothing awaits from here to the notifications, so no other sync can save in between. Expired, logged out,
            // another login or a newer sync: no effect; a later sync announces it.
            guard !Task.isCancelled, account == AppStore.account, SyncOrder.accepts(order) else { return false }
            let disk = Snapshot.stamp == file ? old : Snapshot.load()  // the same file as before the download
            new.keepLocalState(previous: old, saved: disk, base: old)
            guard new.save() else { return false }
            SyncOrder.commit(order)
            Notifier.post(old: disk ?? old, new: new, server: server)
            await LessonLive.sync(new.widgetLessons, canStart: false)
            return true
        } catch {
            log.error("background refresh failed: \(logSummary(error), privacy: .public)")
            // offline too: hand the activity over to end at the last lesson, unless a newer sync set it or iOS expired this
            // task (the newest saved lessons are used)
            if !Task.isCancelled, account == AppStore.account, SyncOrder.accepts(order), let latest = Snapshot.load() {
                await LessonLive.sync(latest.widgetLessons, canStart: false)
            }
            return false
        }
    }
}
