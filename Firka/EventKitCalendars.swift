import EventKit

/// The export's calendar database: EventKit, kept to the dedicated calendar (it never lists or reads other calendars'
/// events). Full access: with write-only access EventKit sees no events, not even its own, so it couldn't update or
/// remove them.
final class EventKitCalendars: CalendarBackend {
    private let store = EKEventStore()

    var access: CalendarAccess {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: .full
        case .writeOnly: .writeOnly
        case .notDetermined: .notAsked
        default: .denied
        }
    }

    func requestAccess() async -> Bool {
        let granted = (try? await store.requestFullAccessToEvents()) ?? false
        store.reset()  // the calendars as they are now that it can see them
        return granted
    }

    /// The accounts of the user's writable calendars (iCloud, Google…); the phone's own only when there's none: with
    /// iCloud on, a calendar made there doesn't show.
    var sources: [CalendarSource] {
        var seen = Set<String>(), out: [CalendarSource] = []
        for c in store.calendars(for: .event) where c.allowsContentModifications && c.type != .birthday && c.type != .subscription {
            guard seen.insert(c.source.sourceIdentifier).inserted else { continue }
            out.append(CalendarSource(id: c.source.sourceIdentifier, title: Self.name(c.source)))
        }
        if out.isEmpty, let local = store.sources.first(where: { $0.sourceType == .local }) {
            out.append(CalendarSource(id: local.sourceIdentifier, title: Self.name(local)))
        }
        return out
    }
    var defaultSource: String? { store.defaultCalendarForNewEvents?.source.sourceIdentifier }
    private static func name(_ s: EKSource) -> String { s.sourceType == .local ? "Ezen az iPhone-on" : s.title }

    private func writable(_ id: String) -> EKCalendar? {
        store.calendar(withIdentifier: id).flatMap { $0.allowsContentModifications ? $0 : nil }
    }
    func calendarExists(_ id: String) -> Bool { writable(id) != nil }
    func source(of calendar: String) -> String? { writable(calendar).map { Self.name($0.source) } }
    func calendars(titled title: String) -> [String] {
        store.calendars(for: .event).filter { $0.title == title && $0.allowsContentModifications }.map(\.calendarIdentifier)
    }

    func createCalendar(title: String, source: String) throws -> String {
        guard let s = store.source(withIdentifier: source) else { throw CocoaError(.fileNoSuchFile) }
        let c = EKCalendar(for: .event, eventStore: store)
        c.title = title
        c.source = s
        try store.saveCalendar(c, commit: true)
        return c.calendarIdentifier
    }

    func removeCalendar(_ id: String) throws {
        guard let c = writable(id) else { return }
        try store.removeCalendar(c, commit: true)
    }

    func events(in calendar: String, from: Date, to: Date) -> [CalendarPlan.Event] {
        guard let c = writable(calendar) else { return [] }
        return store.events(matching: store.predicateForEvents(withStart: from, end: to, calendars: [c])).map {
            CalendarPlan.Event(id: $0.eventIdentifier, key: CalendarPlan.key(from: $0.url), title: $0.title ?? "",
                               start: $0.startDate, end: $0.endDate, room: $0.location)
        }
    }

    /// Batched and committed once; on a failure the batch is dropped (`reset`), and a partly committed one is finished
    /// by the next refresh (the plan removes a second copy).
    func apply(_ plan: CalendarPlan.Plan, to calendar: String) throws {
        guard !plan.isEmpty else { return }
        guard let c = writable(calendar) else { throw CocoaError(.fileNoSuchFile) }
        func fill(_ e: EKEvent, _ w: CalendarPlan.Want) {
            e.calendar = c
            e.title = w.title
            e.startDate = w.start
            e.endDate = w.end
            e.location = w.room
            e.timeZone = .school
            e.url = CalendarPlan.marker(w.key)
        }
        do {
            for w in plan.add {
                let e = EKEvent(eventStore: store)
                fill(e, w)
                try store.save(e, span: .thisEvent, commit: false)
            }
            for u in plan.update {
                guard let e = store.event(withIdentifier: u.event), e.calendar.calendarIdentifier == c.calendarIdentifier else { continue }
                fill(e, u.to)
                try store.save(e, span: .thisEvent, commit: false)
            }
            for id in plan.remove {
                guard let e = store.event(withIdentifier: id), e.calendar.calendarIdentifier == c.calendarIdentifier else { continue }
                try store.remove(e, span: .thisEvent, commit: false)
            }
            try store.commit()
        } catch {
            store.reset()
            throw error
        }
    }
}
